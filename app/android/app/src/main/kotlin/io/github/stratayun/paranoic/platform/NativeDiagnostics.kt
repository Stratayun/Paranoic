package io.github.stratayun.paranoic.platform

import android.content.Context
import android.os.Build
import android.os.Debug
import android.os.StatFs
import java.util.ArrayDeque

/**
 * Privacy-safe, RAM-only native diagnostic ring buffer for Android host code.
 * Never stores secrets, passwords, file contents, or raw personal file paths.
 */
object NativeDiagnostics {
    private const val MAX_EVENTS = 80
    private val lock = Any()
    private val events = ArrayDeque<Map<String, Any>>(MAX_EVENTS)

    private val pathRegex = Regex("""/(storage|sdcard|data|mnt|vendor|system)/[^\s'",;:\])]+""")

    fun sanitize(raw: String?): String {
        if (raw.isNullOrBlank()) return ""
        return raw
            .replace(pathRegex) { match ->
                val v = match.value
                when {
                    v.startsWith("/storage/") || v.startsWith("/sdcard/") -> "<storage>/…"
                    v.startsWith("/data/") -> "<app-data>/…"
                    else -> "<sys>/…"
                }
            }
            .replace('\n', ' ')
            .trim()
            .take(220)
    }

    fun record(
        layer: String,
        code: String,
        message: String,
        severity: String = "error",
        throwable: Throwable? = null,
    ) {
        val detail = buildString {
            val clean = sanitize(message)
            if (clean.isNotEmpty()) append(clean)
            if (throwable != null) {
                if (isNotEmpty()) append(" · ")
                append(throwable.javaClass.simpleName)
                val tm = sanitize(throwable.message)
                if (tm.isNotEmpty()) {
                    append(": ")
                    append(tm)
                }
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
