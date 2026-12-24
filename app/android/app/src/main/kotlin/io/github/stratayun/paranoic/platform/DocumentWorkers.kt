package io.github.stratayun.paranoic.platform

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Binder
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.ParcelFileDescriptor
import android.os.Process
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructPollfd
import java.io.FileDescriptor
import java.io.InputStream
import java.io.OutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

internal object WorkerProtocol {
    const val START = 1
    const val STOP = 2
    const val READY = 3
}

/** The app side of the isolated decoder service, called by the Rust core through JNI (`jni_workers.rs`).
 * Each session is one bound worker and two pipes; there is no same-UID launch.
 * `start` returns the session id, or a negative code: -2 unsupported, -3 failed, -4 busy. */
object DocumentWorkers {
    @Volatile private var context: Context? = null
    /** Text recognition: started by [OcrEngine], not by the core. */
    const val OCR = 7

    private val slots = Semaphore(2)
    // A page is read for seconds: that must not keep pictures and documents waiting for a place.
    private val ocrSlot = Semaphore(1)
    private val next = AtomicLong(1)
    private val sessions = ConcurrentHashMap<Long, Session>()
    private val replies by lazy {
        Messenger(Handler(Looper.getMainLooper()) { message ->
            if (message.what == WorkerProtocol.READY) {
                val state = sessions[message.data.getLong("id")]
                if (state != null && !state.closed.get()) {
                    // Fail closed if a manifest or packaging change lost the isolated UID;
                    // otherwise preserve the worker's own error code (0 ok, 2 unsupported, 3 failed, 4 busy).
                    val isolated = message.data.getInt("uid", Process.myUid()) != Process.myUid()
                    val remoteErr = message.data.getInt("error", 3)
                    state.error = if (!isolated) 2 else remoteErr
                    state.ready.countDown()
                }
            }
            true
        })
    }

    fun init(context: Context) { this.context = context.applicationContext }

    private class Session(
        val id: Long,
        val slot: Semaphore,
        val context: Context,
        val inputFd: FileDescriptor,
        val outputFd: FileDescriptor,
        val input: InputStream,
        val output: OutputStream,
    ) : ServiceConnection {
        val owner = Binder()
        val closed = AtomicBoolean(false)
        val bound = AtomicBoolean(false)
        val connected = CountDownLatch(1)
        val ready = CountDownLatch(1)
        @Volatile var remote: Messenger? = null
        @Volatile var error: Int = 3
        override fun onServiceConnected(name: ComponentName, binder: IBinder) {
            if (!closed.get()) remote = Messenger(binder)
            connected.countDown()
        }
        override fun onServiceDisconnected(name: ComponentName) { close() }
        override fun onBindingDied(name: ComponentName) { close() }
        override fun onNullBinding(name: ComponentName) { close() }
        fun unbind() {
            if (bound.compareAndSet(true, false)) try { context.unbindService(this) } catch (_: Exception) {}
        }
        fun close() {
            if (!closed.compareAndSet(false, true)) return
            try {
                remote?.send(Message.obtain().apply {
                    what = WorkerProtocol.STOP
                    data = Bundle().apply { putLong("id", id) }
                })
            } catch (_: Exception) {}
            try { output.close() } catch (_: Exception) {}
            try { input.close() } catch (_: Exception) {}
            connected.countDown(); ready.countDown()
            sessions.remove(id, this)
            unbind()
            slot.release()
        }
    }

    @JvmStatic
    fun start(kind: Int): Long {
        val context = context ?: return -2
        if (kind !in 1..OCR || Looper.myLooper() == Looper.getMainLooper()) return -2
        val slot = if (kind == OCR) ocrSlot else slots
        val acquired = try { slot.tryAcquire(5, TimeUnit.SECONDS) } catch (_: InterruptedException) { false }
        if (!acquired) return -4
        var state: Session? = null
        var toWorker: Array<ParcelFileDescriptor>? = null
        var fromWorker: Array<ParcelFileDescriptor>? = null
        var adopted = false
        try {
            val id = next.getAndIncrement()
            check(id > 0)
            val inputPipe = ParcelFileDescriptor.createReliablePipe().also { toWorker = it }
            val outputPipe = ParcelFileDescriptor.createReliablePipe().also { fromWorker = it }
            val readFd = outputPipe[0].fileDescriptor
            val writeFd = inputPipe[1].fileDescriptor
            val active = Session(id, slot, context, readFd, writeFd, ParcelFileDescriptor.AutoCloseInputStream(outputPipe[0]),
                ParcelFileDescriptor.AutoCloseOutputStream(inputPipe[1]))
            state = active
            sessions[id] = active
            check(context.bindService(Intent(context, DocumentWorkerService::class.java), active, Context.BIND_AUTO_CREATE))
            active.bound.set(true)
            if (active.closed.get()) { active.unbind(); error("Worker binding closed") }
            check(active.connected.await(10, TimeUnit.SECONDS) && !active.closed.get())
            checkNotNull(active.remote).send(Message.obtain().apply {
                what = WorkerProtocol.START
                replyTo = replies
                data = Bundle().apply {
                    putLong("id", id); putInt("kind", kind); putBinder("owner", active.owner)
                    putParcelable("input", inputPipe[0]); putParcelable("output", outputPipe[1])
                }
            })
            check(active.ready.await(10, TimeUnit.SECONDS) && !active.closed.get())
            if (active.error != 0) return -active.error.toLong()
            adopted = true
            return id
        } catch (_: Exception) {
            return -3
        } finally {
            // Binder duplicated these ends; this process never keeps the worker's ends.
            try { toWorker?.get(0)?.close() } catch (_: Exception) {}
            try { fromWorker?.get(1)?.close() } catch (_: Exception) {}
            if (!adopted) {
                if (state != null) state.close() else {
                    try { toWorker?.get(1)?.close() } catch (_: Exception) {}
                    try { fromWorker?.get(0)?.close() } catch (_: Exception) {}
                    slot.release()
                }
            }
        }
    }

    private fun awaitPipe(state: Session, fd: FileDescriptor, events: Int) {
        val pfd = StructPollfd().apply {
            this.fd = fd
            this.events = events.toShort()
        }
        while (true) {
            check(!state.closed.get())
            pfd.revents = 0
            val ready = try {
                Os.poll(arrayOf(pfd), 250)
            } catch (e: ErrnoException) {
                if (e.errno == OsConstants.EINTR) continue else throw e
            }
            if (ready > 0) {
                if ((pfd.revents.toInt() and OsConstants.POLLNVAL) != 0) error("Worker pipe closed")
                return
            }
        }
    }

    /** Up to [size] bytes from the worker; null on failure.
     * Polls in short slices so [stop] / deadline cancellation wakes a stalled pipe promptly. */
    @JvmStatic
    fun receive(id: Long, size: Int): ByteArray? = try {
        require(size in 1..1048576)
        val state = sessions[id] ?: error("Worker closed")
        awaitPipe(state, state.inputFd, OsConstants.POLLIN or OsConstants.POLLHUP or OsConstants.POLLERR)
        check(!state.closed.get())
        val bytes = ByteArray(size)
        try {
            val count = state.input.read(bytes).coerceAtLeast(0)
            check(!state.closed.get())
            bytes.copyOf(count)
        } finally { bytes.fill(0) }
    } catch (_: Exception) { null }

    @JvmStatic
    fun send(id: Long, data: ByteArray): Int = try {
        require(data.size <= 1048576)
        val state = sessions[id] ?: error("Worker closed")
        var offset = 0
        while (offset < data.size) {
            awaitPipe(state, state.outputFd, OsConstants.POLLOUT or OsConstants.POLLHUP or OsConstants.POLLERR)
            check(!state.closed.get())
            val chunk = minOf(4096, data.size - offset)
            state.output.write(data, offset, chunk)
            offset += chunk
        }
        state.output.flush()
        check(!state.closed.get()); 0
    } catch (_: Exception) { 3 } finally { data.fill(0) }

    @JvmStatic
    fun stop(id: Long) { sessions[id]?.close() }
}
