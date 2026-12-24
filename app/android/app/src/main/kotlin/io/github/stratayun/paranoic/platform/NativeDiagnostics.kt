package io.github.stratayun.paranoic.platform

import android.content.Context
import android.os.Build
import android.os.Debug
import android.os.StatFs
import android.system.ErrnoException
import android.system.OsConstants
import java.util.ArrayDeque

/**
 * Privacy-safe, RAM-only native diagnostic ring buffer for Android host code.
 * Never stores secrets, passwords, file contents, file names, or paths.
 */
object NativeDiagnostics {
    private const val MAX_EVENTS = 80
    private val lock = Any()
    private val events = ArrayDeque<Map<String, Any>>(MAX_EVENTS)

    /**
     * What may be said about an exception: its type, the system error and the place in the code. Its text may hold a
     * file name in any form, and no pattern tells a name from a word, so the text itself never gets into the report.
     */
    fun describe(error: Throwable): String = buildString {
        append(error.javaClass.simpleName)
        generateSequence(error) { it.cause }.take(5).filterIsInstance<ErrnoException>().firstOrNull()?.let {
            append(" (").append(OsConstants.errnoName(it.errno) ?: "errno=${it.errno}").append(')')
        }
        error.stackTrace.firstOrNull { it.className.startsWith("io.github.stratayun.paranoic") }?.let {
            append(" at ").append(it.className.substringAfterLast('.')).append('.').append(it.methodName)
            append(':').append(it.lineNumber)
        }
    }

    /** [message] is a fixed text of the app: no names, no paths, no text of an exception ([describe] is for those). */
    fun record(
        layer: String,
        code: String,
        message: String,
        severity: String = "error",
        throwable: Throwable? = null,
    ) {
        val detail = buildString {
            append(message)
            if (throwable != null) {
                if (isNotEmpty()) append(" · ")
                append(describe(throwable))
            }
        }.take(240)

        val item = mapOf<String, Any>(
            "atMs" to System.currentTimeMillis(),
            "severity" to severity,
            "layer" to layer,
            "code" to code.take(40),
            "detail" to detail,
        )
        synchronized(lock) {
            if (events.size >= MAX_EVENTS) events.removeFirst()
            events.addLast(item)
        }
    }

    fun clear() {
        synchronized(lock) { events.clear() }
    }

    fun snapshot(context: Context): Map<String, Any> {
        val rt = Runtime.getRuntime()
        val usedMb = ((rt.totalMemory() - rt.freeMemory()) / (1024L * 1024L)).toInt()
        val maxMb = (rt.maxMemory() / (1024L * 1024L)).toInt()
        val nativeHeapMb = (Debug.getNativeHeapAllocatedSize() / (1024L * 1024L)).toInt().coerceAtLeast(0)
        var storageFreeMb = 0
        var storageTotalMb = 0
        try {
            val stat = StatFs(context.filesDir.path)
            storageFreeMb = (stat.availableBytes / (1024L * 1024L)).toInt().coerceAtLeast(0)
            storageTotalMb = (stat.totalBytes / (1024L * 1024L)).toInt().coerceAtLeast(0)
        } catch (_: Throwable) {
        }
        val (safRead, safWrite) = SafBridge.activeSessionCounts()
        val copy = synchronized(lock) { events.toList() }
        return mapOf(
            "sdkInt" to Build.VERSION.SDK_INT,
            "release" to (Build.VERSION.RELEASE ?: ""),
            "manufacturer" to (Build.MANUFACTURER ?: ""),
            "model" to (Build.MODEL ?: ""),
            "abis" to Build.SUPPORTED_ABIS.joinToString(", "),
            "heapUsedMb" to usedMb,
            "heapMaxMb" to maxMb,
            "nativeHeapMb" to nativeHeapMb,
            "storageFreeMb" to storageFreeMb,
            "storageTotalMb" to storageTotalMb,
            "safReadSessions" to safRead,
            "safWriteSessions" to safWrite,
            "storageGranted" to StorageAccess.granted(context),
            "events" to copy,
        )
    }
}
