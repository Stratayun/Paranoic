package io.github.stratayun.paranoic.platform

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.StatFs
import android.provider.OpenableColumns
import java.io.File
import java.io.FileOutputStream
import java.security.SecureRandom
import java.util.concurrent.Executors

/**
 * Receives files shared from other apps via `ACTION_SEND` / `ACTION_SEND_MULTIPLE`, or opened with
 * Paranoic via `ACTION_VIEW`.
 * Copies untrusted `content://` streams into a private staging folder with strict global storage
 * budgets ([IncomingStorageBudget]), count ceilings, and a free-space reserve floor, then hands
 * staged paths to Dart/Rust for full security inspection before the owner confirms saving.
 * Never saves directly into user storage and never bypasses App Lock.
 */
object IncomingShare {
    private const val MAX_FILES = 50
    private const val MAX_FILE_BYTES = 512L shl 20
    private const val MAX_TOTAL_BYTES = 1024L shl 20
    /** Minimum free space that must remain on cache storage after staging. */
    private const val MIN_FREE_RESERVE_BYTES = 128L shl 20
    private const val FREE_CHECK_INTERVAL_BYTES = 1L shl 20
    private const val STAGING_DIR = "incoming_share"

    private val pool = Executors.newSingleThreadExecutor { r ->
        Thread(r, "paranoic-incoming-share").apply { isDaemon = true }
    }
    private val random = SecureRandom()
    private val lock = Any()
    private val pending = ArrayList<Map<String, Any>>()

    /**
     * Global storage budget across ALL pending incoming shares.
     * Enforces:
     * - global cap (`MAX_TOTAL_BYTES`, 1 GiB) across all staged + in-flight files;
     * - per-file ceiling (`MAX_FILE_BYTES`, 512 MiB);
     * - free-space reserve floor (`MIN_FREE_RESERVE_BYTES`, 128 MiB) via [StatFs].
     */
    private class IncomingStorageBudget {
        private var stagedBytes: Long = 0L
        private var reservedBytes: Long = 0L

        fun syncFromDisk(dir: File) {
            synchronized(lock) {
                stagedBytes = measureDiskStaged(dir)
            }
        }

        fun maxAllowedForNextFile(dir: File): Long = synchronized(lock) {
            stagedBytes = measureDiskStaged(dir)
            val capRemaining = (MAX_TOTAL_BYTES - stagedBytes - reservedBytes).coerceAtLeast(0L)
            val diskRemaining = freeSpaceHeadroom(dir, reservedBytes)
            minOf(capRemaining, diskRemaining, MAX_FILE_BYTES)
        }

        fun tryReserve(dir: File, bytes: Long): Long {
            if (bytes <= 0L) return 0L
            synchronized(lock) {
                stagedBytes = measureDiskStaged(dir)
                val capRemaining = (MAX_TOTAL_BYTES - stagedBytes - reservedBytes).coerceAtLeast(0L)
                val diskRemaining = freeSpaceHeadroom(dir, reservedBytes)
                val allowed = minOf(capRemaining, diskRemaining, MAX_FILE_BYTES)
                if (bytes > allowed) return -1L
                reservedBytes += bytes
                return bytes
            }
        }

        fun commit(reserved: Long, actualWritten: Long) {
            synchronized(lock) {
                reservedBytes = (reservedBytes - reserved).coerceAtLeast(0L)
                stagedBytes = (stagedBytes + actualWritten).coerceAtLeast(0L)
            }
        }

        fun release(reserved: Long) {
            synchronized(lock) {
                reservedBytes = (reservedBytes - reserved).coerceAtLeast(0L)
            }
        }

        fun hasDiskReserve(dir: File): Boolean = synchronized(lock) {
            freeSpaceHeadroom(dir, reservedBytes) > 0L
        }

        private fun measureDiskStaged(dir: File): Long {
            if (!dir.isDirectory) return 0L
            var sum = 0L
            dir.listFiles()?.forEach { f ->
                if (f.isFile) sum += f.length().coerceAtLeast(0L)
            }
            return sum
        }

        private fun freeSpaceHeadroom(dir: File, reserved: Long): Long = try {
            val stats = StatFs(dir.absolutePath)
            (stats.availableBytes - MIN_FREE_RESERVE_BYTES - reserved).coerceAtLeast(0L)
        } catch (_: Throwable) {
            0L
        }
    }

    private val budget = IncomingStorageBudget()

    private fun stagingDir(context: Context): File =
        File(context.cacheDir, STAGING_DIR).apply { mkdirs() }

    /** Removes leftover staged files older than one hour (e.g. after a crash or swiped app). */
    fun pruneStale(context: Context) {
        // The camera plugin's own temporary shots: deleted right after reading, unless the system killed the app then.
        context.cacheDir.listFiles { f -> f.isFile && f.name.startsWith("CAP") && f.name.endsWith(".jpg") }
            ?.forEach { f -> try { f.delete() } catch (_: Throwable) { } }
        val dir = File(context.cacheDir, STAGING_DIR)
        if (!dir.isDirectory) return
        val cutoff = System.currentTimeMillis() - 3_600_000L
        dir.listFiles()?.forEach { f ->
            if (f.isFile && f.lastModified() < cutoff) {
                try { f.delete() } catch (_: Throwable) { }
            }
        }
        budget.syncFromDisk(dir)
    }

    /** Captures a `SEND`, `SEND_MULTIPLE` or `VIEW` intent off the UI thread and invokes [onReady] when queued. */
    fun capture(context: Context, intent: Intent?, onReady: () -> Unit): Boolean {
        if (intent == null) return false
        val action = intent.action
        val view = action == Intent.ACTION_VIEW
        if (!view && action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return false

        val uris = ArrayList<Uri>()
        if (view) {
            intent.data?.let(uris::add)
        } else if (action == Intent.ACTION_SEND) {
            val stream = parcelableUri(intent, Intent.EXTRA_STREAM)
            if (stream != null) uris.add(stream)
        } else {
            uris.addAll(parcelableUriList(intent, Intent.EXTRA_STREAM))
        }
        val extraText = if (uris.isEmpty() && !view) intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString() else null
        if (uris.isEmpty() && extraText.isNullOrEmpty()) return false

        val appCtx = context.applicationContext
        val fallbackMime = intent.type ?: "application/octet-stream"
        pool.execute {
            val staged = ArrayList<Map<String, Any>>()
            val dir = stagingDir(appCtx)
            budget.syncFromDisk(dir)

            if (uris.isNotEmpty()) {
                for (uri in uris.take(MAX_FILES)) {
                    val allowed = budget.maxAllowedForNextFile(dir)
                    if (allowed <= 0L) {
                        NativeDiagnostics.record("share", "INCOMING_BUDGET_EXCEEDED", "Incoming share staging budget or free-space reserve reached")
                        break
                    }
                    val item = stageUri(appCtx, dir, uri, fallbackMime, allowed)
                    if (item != null) {
                        staged.add(item)
                    }
                }
            } else if (!extraText.isNullOrEmpty()) {
                val item = stageText(dir, extraText)
                if (item != null) staged.add(item)
            }

            // Somebody waits for an opened file on the screen: a refusal is said, not swallowed.
            if (view && staged.isEmpty()) staged.add(mapOf("stagedPath" to ""))
            if (staged.isNotEmpty()) {
                synchronized(lock) { pending.addAll(staged.map { it + ("view" to view) }) }
                onReady()
            }
        }
        return true
    }

    /** Atomically drains currently queued staged files for Dart inspection. */
    fun takePending(): List<Map<String, Any>> = synchronized(lock) {
        if (pending.isEmpty()) return emptyList()
        val copy = ArrayList(pending)
        pending.clear()
        copy
    }

    /** Deletes staged temporary files (restricted strictly to our own staging directory). */
    fun discard(context: Context, paths: List<String>) {
        val dir = stagingDir(context).canonicalFile
        for (p in paths) {
            try {
                val f = File(p).canonicalFile
                if (f.parentFile == dir && f.isFile) f.delete()
            } catch (_: Throwable) { }
        }
        budget.syncFromDisk(dir)
    }

    private fun nextToken(): String {
        val bytes = ByteArray(12)
        random.nextBytes(bytes)
        val sb = StringBuilder(24)
        for (b in bytes) sb.append(String.format("%02x", b))
        return sb.toString()
    }

    private fun stageText(dir: File, text: String): Map<String, Any>? {
        val bytes = text.toByteArray(Charsets.UTF_8)
        val len = bytes.size.toLong()
        if (len > MAX_FILE_BYTES) return null
        val reserved = budget.tryReserve(dir, len)
        if (reserved < 0L) return null
        val dest = File(dir, "share_${nextToken()}.tmp")
        var committed = false
        return try {
            FileOutputStream(dest).use { out ->
                out.write(bytes)
                out.flush()
            }
            budget.commit(reserved, len)
            committed = true
            mapOf(
                "stagedPath" to dest.absolutePath,
                "name" to "shared_note.txt",
                "mime" to "text/plain",
                "bytes" to len,
            )
        } catch (_: Throwable) {
            try { dest.delete() } catch (_: Throwable) { }
            null
        } finally {
            if (!committed) {
                budget.release(reserved)
                budget.syncFromDisk(dir)
            }
        }
    }

    /**
     * Only accept external `content://` URIs. Refuses `file://`, empty authorities,
     * our own package authorities (e.g. `${packageName}.openwith`, with or without `userId@`),
     * and any path referencing our own private app data directories.
     */
    internal fun isSafeExternalUri(context: Context, uri: Uri): Boolean {
        val scheme = uri.scheme?.lowercase() ?: return false
        if (scheme != "content") return false
        val rawAuthority = uri.authority?.trim().orEmpty()
        if (rawAuthority.isEmpty()) return false
        val authority = rawAuthority.substringAfterLast('@').lowercase()
        val pkg = context.packageName.lowercase()
        if (authority == pkg || authority.startsWith("$pkg.")) return false
        val path = uri.path.orEmpty()
        if (path.isNotEmpty()) {
            val privateRoots = listOfNotNull(
                try { context.filesDir.canonicalPath } catch (_: Throwable) { context.filesDir.absolutePath },
                try { context.cacheDir.canonicalPath } catch (_: Throwable) { context.cacheDir.absolutePath },
                try { context.applicationInfo.dataDir } catch (_: Throwable) { null },
            ).filter { it.isNotBlank() }
            for (root in privateRoots) {
                if (path == root || path.startsWith("$root/")) return false
            }
        }
        return true
    }

    private fun stageUri(
        context: Context,
        dir: File,
        uri: Uri,
        fallbackMime: String,
        maxBytes: Long,
    ): Map<String, Any>? {
        if (!isSafeExternalUri(context, uri)) {
            NativeDiagnostics.record("share", "INCOMING_URI_REFUSED", "Rejected incoming share URI with disallowed scheme or authority")
            return null
        }
        val resolver = context.contentResolver
        var displayName = ""
        var declaredSize = -1L
        try {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    displayName = c.getString(0) ?: ""
                    if (!c.isNull(1)) declaredSize = c.getLong(1)
                }
            }
        } catch (_: Throwable) { }
        if (displayName.isBlank()) {
            displayName = uri.lastPathSegment?.substringAfterLast('/') ?: "shared_file"
        }
        if (declaredSize > maxBytes) {
            NativeDiagnostics.record("share", "INCOMING_SIZE_REFUSED", "Declared incoming file size exceeds remaining staging budget")
            return null
        }
        val reserved = if (declaredSize > 0L) {
            val r = budget.tryReserve(dir, declaredSize)
            if (r < 0L) return null
            r
        } else {
            0L
        }
        val mime = try { resolver.getType(uri) } catch (_: Throwable) { null } ?: fallbackMime

        val dest = File(dir, "share_${nextToken()}.tmp")
        var committed = false
        return try {
            var written = 0L
            var nextReserveCheck = FREE_CHECK_INTERVAL_BYTES
            var exceeded = false
            resolver.openInputStream(uri)?.use { input ->
                FileOutputStream(dest).use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        written += n
                        if (written > maxBytes) {
                            exceeded = true
                            break
                        }
                        if (written >= nextReserveCheck) {
                            nextReserveCheck = written + FREE_CHECK_INTERVAL_BYTES
                            if (!budget.hasDiskReserve(dir)) {
                                exceeded = true
                                break
                            }
                        }
                        out.write(buf, 0, n)
                    }
                    out.flush()
                }
            } ?: return null
            if (exceeded || !budget.hasDiskReserve(dir)) {
                try { dest.delete() } catch (_: Throwable) { }
                return null
            }
            budget.commit(reserved, written)
            committed = true
            mapOf(
                "stagedPath" to dest.absolutePath,
                "name" to displayName,
                "mime" to mime,
                "bytes" to written,
            )
        } catch (e: Throwable) {
            try { dest.delete() } catch (_: Throwable) { }
            NativeDiagnostics.record("share", "INCOMING_STAGE_FAIL", "Failed to stage shared URI", throwable = e)
            null
        } finally {
            if (!committed) {
                budget.release(reserved)
                budget.syncFromDisk(dir)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun parcelableUri(intent: Intent, key: String): Uri? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(key, Uri::class.java)
        } else {
            intent.getParcelableExtra(key)
        }

    @Suppress("DEPRECATION")
    private fun parcelableUriList(intent: Intent, key: String): List<Uri> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayListExtra(key, Uri::class.java).orEmpty()
        } else {
            intent.getParcelableArrayListExtra<Uri>(key).orEmpty()
        }
}
