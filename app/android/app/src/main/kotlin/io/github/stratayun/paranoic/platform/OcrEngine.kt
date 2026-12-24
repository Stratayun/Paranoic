package io.github.stratayun.paranoic.platform

import android.content.Context
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * Offline text recognition (Tesseract, bundled models). The picture is decoded and read in the isolated document
 * worker, as PDF and archives are; here only the request goes out and the text comes back.
 * The protocol is described in `ocr_worker.rs`.
 */
object OcrEngine {
    private const val MAX_INPUT_BYTES = 24 * 1024 * 1024
    private const val MAX_TEXT_BYTES = 1024 * 1024
    private const val CHUNK = 1024 * 1024
    private const val TIMEOUT_SECONDS = 150L
    private val MODELS = linkedMapOf("rus" to 1, "eng" to 2)
    private val executor = Executors.newSingleThreadExecutor()
    private val watchdog = Executors.newSingleThreadScheduledExecutor()

    fun recognizeAsync(
        context: Context,
        imageBytes: ByteArray,
        languages: String,
        callback: (String?) -> Unit,
    ) {
        val appContext = context.applicationContext
        executor.execute {
            val text = try {
                removeOldModels(appContext)
                recognize(appContext, imageBytes, languages)
            } catch (t: Throwable) {
                NativeDiagnostics.record("ocr", "OCR_FAIL", "Recognition failed", throwable = t)
                null
            } finally {
                imageBytes.fill(0)
            }
            callback(text)
        }
    }

    /** Earlier versions unpacked the models into the app's folder; nothing reads them now. */
    private fun removeOldModels(context: Context) {
        val old = File(context.noBackupFilesDir, "ocr")
        if (old.exists()) old.deleteRecursively()
    }

    private fun recognize(context: Context, image: ByteArray, languages: String): String? {
        if (image.isEmpty() || image.size > MAX_INPUT_BYTES) return null
        val chosen = MODELS.filterKeys { it in languages.split('+') }.ifEmpty { MODELS }
        val id = DocumentWorkers.start(DocumentWorkers.OCR)
        if (id <= 0) throw IOException("worker not started")
        val deadline: ScheduledFuture<*> = watchdog.schedule({ DocumentWorkers.stop(id) }, TIMEOUT_SECONDS, TimeUnit.SECONDS)
        try {
            send(id, byteArrayOf(chosen.size.toByte()))
            for ((name, code) in chosen) {
                send(id, byteArrayOf(code.toByte()))
                sendBlock(id, context.assets.open("tessdata/$name.traineddata").use { it.readBytes() })
            }
            sendBlock(id, image)
            val status = receive(id, 1)[0].toInt()
            if (status != 0) {
                NativeDiagnostics.record("ocr", "OCR_REFUSED", "Worker status $status")
                return null
            }
            val size = ByteBuffer.wrap(receive(id, 4)).order(ByteOrder.LITTLE_ENDIAN).int
            if (size !in 0..MAX_TEXT_BYTES) throw IOException("reply too long")
            val text = receive(id, size)
            return try { String(text, Charsets.UTF_8).trim() } finally { text.fill(0) }
        } finally {
            deadline.cancel(false)
            DocumentWorkers.stop(id)
        }
    }

    private fun sendBlock(id: Long, data: ByteArray) {
        send(id, ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putLong(data.size.toLong()).array())
        var offset = 0
        while (offset < data.size) {
            val end = minOf(offset + CHUNK, data.size)
            send(id, data.copyOfRange(offset, end))
            offset = end
        }
    }

    private fun send(id: Long, data: ByteArray) {
        if (DocumentWorkers.send(id, data) != 0) throw IOException("worker stopped")
    }

    private fun receive(id: Long, size: Int): ByteArray {
        val out = ByteArray(size)
        var offset = 0
        while (offset < size) {
            val part = DocumentWorkers.receive(id, minOf(CHUNK, size - offset))
            if (part == null || part.isEmpty()) throw IOException("worker stopped")
            part.copyInto(out, offset)
            offset += part.size
            part.fill(0)
        }
        return out
    }
}
