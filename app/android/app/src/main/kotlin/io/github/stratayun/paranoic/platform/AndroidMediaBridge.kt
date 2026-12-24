package io.github.stratayun.paranoic.platform

import android.content.ContentUris
import android.content.Context
import android.database.ContentObserver
import android.graphics.Bitmap
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Size
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Thin Android native media catalog and thumbnail bridge called directly from Rust via JNI
 * (`paranoic-host-android/src/jni_media.rs`). Only ordinary shared-storage files ever reach
 * this class; encrypted vaults stay strictly isolated in Rust + workers.
 */
object AndroidMediaBridge {
    @Volatile private var appContext: Context? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var mediaObserver: ContentObserver? = null
    private var debounceNotify: Runnable? = null

    private const val MAX_URI_CACHE = 20_000
    private val uriCache = object : LinkedHashMap<String, Uri>(1024, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Uri>?): Boolean = size > MAX_URI_CACHE
    }

    /** Short-lived RAM tombstones for paths deleted/trashed/moved by Paranoic so MediaStore lag never brings back ghosts. */
    private const val MAX_TOMBSTONES = 4096
    private const val TOMBSTONE_TTL_MS = 30_000L
    private val removedPaths = LinkedHashMap<String, Long>(256)

    private val videoPool = Executors.newFixedThreadPool(3) { runnable ->
        Thread(runnable, "paranoic-video-thumb").apply { isDaemon = true }
    }

    private val mediaIndexPool = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "paranoic-media-index").apply { isDaemon = true }
    }

    private val docExt = hashSetOf(
        "pdf", "docx", "odt", "xlsx", "ods", "epub", "fb2", "txt", "md", "markdown"
    )
    private val archiveExt = hashSetOf("zip", "7z", "rar", "tar", "gz", "xz", "zst", "bz2", "age")

    fun init(context: Context) {
        appContext = context.applicationContext
    }

    /**
     * Watches Android MediaStore for newly saved screenshots, photos, videos and audio while the
     * app is visible. Debounced (450 ms) so IS_PENDING=1 -> IS_PENDING=0 writes coalesce cleanly.
     */
    fun startObserving(context: Context, onChanged: () -> Unit) {
        stopObserving(context)
        val notify = Runnable { onChanged() }
        debounceNotify = notify
        val observer = object : ContentObserver(mainHandler) {
            override fun onChange(selfChange: Boolean) {
                mainHandler.removeCallbacks(notify)
                mainHandler.postDelayed(notify, 450L)
            }
        }
        val resolver = context.applicationContext.contentResolver
        try {
            resolver.registerContentObserver(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, true, observer)
            resolver.registerContentObserver(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, true, observer)
            resolver.registerContentObserver(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, true, observer)
            mediaObserver = observer
        } catch (_: Exception) {
            debounceNotify = null
        }
    }

    fun stopObserving(context: Context) {
        debounceNotify?.let { mainHandler.removeCallbacks(it) }
        debounceNotify = null
        val observer = mediaObserver ?: return
        mediaObserver = null
        try {
            context.applicationContext.contentResolver.unregisterContentObserver(observer)
        } catch (_: Exception) { }
    }

    private fun liveRemovedSnapshot(): Set<String> {
        val now = System.currentTimeMillis()
        synchronized(removedPaths) {
            if (removedPaths.isEmpty()) return emptySet()
            val it = removedPaths.entries.iterator()
            while (it.hasNext()) {
                if (now - it.next().value > TOMBSTONE_TTL_MS) it.remove()
            }
            return if (removedPaths.isEmpty()) emptySet() else HashSet(removedPaths.keys)
        }
    }

    private fun expandPathVariants(paths: List<String>): List<String> {
        val out = LinkedHashSet<String>(paths.size * 2)
        for (raw in paths) {
            if (raw.isEmpty()) continue
            out.add(raw)
            try {
                val canon = File(raw).canonicalPath
                if (canon.isNotEmpty()) out.add(canon)
            } catch (_: Exception) { }
            if (raw.startsWith("/sdcard/")) {
                out.add("/storage/emulated/0/${raw.removePrefix("/sdcard/")}")
            }
        }
        return out.toList()
    }

    /**
     * Immediately hides deleted/trashed/moved paths from MediaStore queries (0 ms) and cleans up
     * stale rows in Android MediaStore asynchronously so ghost thumbnails never reappear.
     */
    @Suppress("DEPRECATION")
    fun notifyPathsRemoved(context: Context, paths: List<String>) {
        val clean = expandPathVariants(paths)
        if (clean.isEmpty()) return
        val now = System.currentTimeMillis()
        synchronized(removedPaths) {
            for (p in clean) {
                removedPaths[p] = now
            }
            while (removedPaths.size > MAX_TOMBSTONES) {
                val firstKey = removedPaths.keys.firstOrNull() ?: break
                removedPaths.remove(firstKey)
            }
        }
        synchronized(uriCache) {
            for (p in clean) uriCache.remove(p)
        }
        val app = context.applicationContext
        mediaIndexPool.execute {
            try {
                MediaScannerConnection.scanFile(app, clean.toTypedArray(), null, null)
            } catch (_: Exception) { }
        }
    }

    /** Clears tombstones and asks Android MediaScanner to index newly added or restored files. */
    fun notifyPathsAdded(context: Context, paths: List<String>) {
        val clean = expandPathVariants(paths)
        if (clean.isEmpty()) return
        synchronized(removedPaths) {
            for (p in clean) removedPaths.remove(p)
        }
        val app = context.applicationContext
        mediaIndexPool.execute {
            try {
                MediaScannerConnection.scanFile(app, clean.toTypedArray(), null, null)
            } catch (_: Exception) { }
        }
    }

    /** Bounded async video frame helper for MainActivity MethodChannel (no unbounded Thread.start). */
    fun videoFrameAsync(path: String, side: Int, callback: (ByteArray?) -> Unit) {
        videoPool.execute {
            val bytes = videoFrame(path, side)
            callback(bytes)
        }
    }

    /** Bounded async MediaIndex query helper for MainActivity MethodChannel. */
    fun mediaIndexAsync(context: Context, callback: (List<Map<String, Any>>) -> Unit) {
        mediaIndexPool.execute {
            val list = MediaIndex.query(context)
            callback(list)
        }
    }

    /**
     * Fast Home-screen recent photos query (`limit = 4`).
     * Reads only the newest matching rows from MediaStore.Images instead of scanning the entire
     * gallery on cold start; strictly skips hidden dot-folders, Android/data|obb, tombstones, and vaults.
     */
    @Suppress("DEPRECATION")
    fun queryRecentPhotosAsync(
        context: Context,
        rootPrefix: String,
        limit: Int,
        callback: (List<Map<String, Any>>) -> Unit,
    ) {
        val app = context.applicationContext
        mediaIndexPool.execute {
            val result = queryRecentPhotos(app, rootPrefix, limit)
            callback(result)
        }
    }

    @Suppress("DEPRECATION")
    private fun queryRecentPhotos(context: Context, rootPrefix: String, limit: Int): List<Map<String, Any>> {
        if (!StorageAccess.granted(context) || rootPrefix.isEmpty()) return emptyList()
        val cap = limit.coerceIn(1, 32)
        val normRoot = try { File(rootPrefix).canonicalPath } catch (_: Exception) { rootPrefix }.trimEnd('/')
        val prefix = "$normRoot/"
        val removed = liveRemovedSnapshot()
        val vaultCache = HashMap<String, Boolean>(16)
        val vaultMarkers = arrayOf("paranoic.vault", "vault.cryptomator", "masterkey.cryptomator")
        val uri = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val columns = arrayOf(
            MediaStore.Images.Media._ID,
            MediaStore.Images.Media.DATA,
            MediaStore.Images.Media.SIZE,
            MediaStore.Images.Media.DATE_MODIFIED,
            MediaStore.MediaColumns.VOLUME_NAME,
        )
        val selection = "${MediaStore.Images.Media.DATA} LIKE ? AND ${MediaStore.Images.Media.SIZE} > 0"
        val args = arrayOf("$prefix%")
        val out = ArrayList<Map<String, Any>>(cap)
        val uris = ArrayList<Pair<String, Uri>>(cap)
        try {
            context.contentResolver.query(
                uri,
                columns,
                selection,
                args,
                "${MediaStore.Images.Media.DATE_MODIFIED} DESC",
            )?.use { c ->
                while (c.moveToNext() && out.size < cap) {
                    val absPath = c.getString(1) ?: continue
                    if (!absPath.startsWith(prefix) || removed.contains(absPath)) continue
                    val rel = absPath.substring(prefix.length)
                    if (rel.isEmpty() || rel.startsWith(".") || rel.contains("/.")) continue
                    val lower = rel.lowercase()
                    if (lower.startsWith("android/data/") || lower.startsWith("android/obb/")) continue
                    if (isInsideVaultDir(normRoot, rel, vaultCache, vaultMarkers)) continue
                    val id = c.getLong(0)
                    val bytes = c.getLong(2).coerceAtLeast(0L)
                    val modifiedMs = c.getLong(3).coerceAtLeast(0L) * 1000L
                    val vol = c.getString(4) ?: "external"
                    val itemUri = ContentUris.withAppendedId(MediaStore.Images.Media.getContentUri(vol), id)
                    uris.add(absPath to itemUri)
                    out.add(
                        mapOf(
                            "path" to rel,
                            "name" to rel.substringAfterLast('/'),
                            "bytes" to bytes,
                            "modifiedMs" to modifiedMs,
                        )
                    )
                }
            }
        } catch (_: Exception) {
            return emptyList()
        }
        if (uris.isNotEmpty()) {
            synchronized(uriCache) {
                for ((p, u) in uris) uriCache[p] = u
            }
        }
        return out
    }

    private fun isInsideVaultDir(
        root: String,
        relPath: String,
        cache: HashMap<String, Boolean>,
        markers: Array<String>,
    ): Boolean {
        val lastSlash = relPath.lastIndexOf('/')
        if (lastSlash <= 0) return false
        val parent = relPath.substring(0, lastSlash)
        var cur = ""
        for (seg in parent.split('/')) {
            cur = if (cur.isEmpty()) seg else "$cur/$seg"
            val cached = cache[cur]
            if (cached != null) {
                if (cached) return true
                continue
            }
            val dir = File(root, cur)
            val isVault = markers.any { File(dir, it).exists() }
            cache[cur] = isVault
            if (isVault) return true
        }
        return false
    }

    /**
     * Queries MediaStore under [rootPrefix] and packs all items into one compact little-endian
     * ByteArray for a single JNI crossing. Also populates [uriCache] so subsequent thumbnails
     * skip SQL lookups completely.
     */
    @JvmStatic
    @Suppress("DEPRECATION")
    fun queryMediaPacked(rootPrefix: String, limit: Int): ByteArray? {
        val context = appContext ?: return null
        if (!StorageAccess.granted(context) || rootPrefix.isEmpty()) return null
        val cap = limit.coerceIn(1, 100_000)
        val normRoot = try { File(rootPrefix).canonicalPath } catch (_: Exception) { rootPrefix }.trimEnd('/')
        val prefix = "$normRoot/"
        val removed = liveRemovedSnapshot()
        val vaultCache = HashMap<String, Boolean>(16)
        val vaultMarkers = arrayOf("paranoic.vault", "vault.cryptomator", "masterkey.cryptomator")
        val uri = MediaStore.Files.getContentUri("external")
        val columns = arrayOf(
            MediaStore.Files.FileColumns._ID,
            MediaStore.Files.FileColumns.DATA,
            MediaStore.Files.FileColumns.SIZE,
            MediaStore.Files.FileColumns.DATE_MODIFIED,
            MediaStore.Video.VideoColumns.DURATION,
            MediaStore.Files.FileColumns.MEDIA_TYPE,
            MediaStore.MediaColumns.VOLUME_NAME,
        )
        val selection = "${MediaStore.Files.FileColumns.MEDIA_TYPE} IN (?, ?, ?) AND ${MediaStore.Files.FileColumns.DATA} LIKE ?"
        val args = arrayOf(
            MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE.toString(),
            MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toString(),
            MediaStore.Files.FileColumns.MEDIA_TYPE_AUDIO.toString(),
            "$prefix%",
        )
        val rows = ArrayList<PackedRow>(256)
        val uris = ArrayList<Pair<String, Uri>>(256)
        try {
            context.contentResolver.query(
                uri, columns, selection, args, "${MediaStore.Files.FileColumns.DATE_MODIFIED} DESC"
            )?.use { c ->
                while (c.moveToNext() && rows.size < cap) {
                    val path = c.getString(1) ?: continue
                    if (!path.startsWith(prefix)) continue
                    if (removed.contains(path)) continue
                    val relative = path.substring(prefix.length)
                    if (relative.isEmpty() || relative.startsWith(".") || relative.contains("/.")) continue
                    val lower = relative.lowercase()
                    if (lower.startsWith("android/data/") || lower.startsWith("android/obb/")) continue
                    if (isInsideVaultDir(normRoot, relative, vaultCache, vaultMarkers)) continue
                    val id = c.getLong(0)
                    val size = c.getLong(2).coerceAtLeast(0L)
                    val modifiedMs = c.getLong(3).coerceAtLeast(0L) * 1000L
                    val durationMs = if (c.isNull(4)) 0L else c.getLong(4).coerceAtLeast(0L)
                    val mediaType = c.getInt(5)
                    val kind = when (mediaType) {
                        MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE -> 0
                        MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO -> 1
                        else -> 2
                    }
                    val vol = c.getString(6) ?: "external"
                    val baseUri = when (mediaType) {
                        MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE -> MediaStore.Images.Media.getContentUri(vol)
                        MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO -> MediaStore.Video.Media.getContentUri(vol)
                        else -> MediaStore.Audio.Media.getContentUri(vol)
                    }
                    uris.add(path to ContentUris.withAppendedId(baseUri, id))
                    rows.add(PackedRow(path, size, modifiedMs, durationMs, kind))
                }
            }
        } catch (_: Exception) {
            return null
        }
        if (rows.isEmpty()) return null
        // The newest last: the cache is bounded and drops what was put first.
        synchronized(uriCache) {
            for ((p, u) in uris.asReversed()) uriCache[p] = u
        }
        val out = ByteArrayOutputStream(rows.size * 96)
        writeU32(out, rows.size)
        for (r in rows) {
            writeString(out, r.path)
            writeU64(out, r.size)
            writeU64(out, r.modifiedMs)
            writeU64(out, r.durationMs)
            out.write(r.kind)
        }
        return out.toByteArray()
    }

    /**
     * Hardware-accelerated thumbnail for an ordinary local image file via Android's out-of-process
     * MediaStore `loadThumbnail` (API 29+). Returns null on miss or undersized micro-thumb so
     * Rust falls back to the isolated image worker instead of decoding untrusted files in-process
     */
    @JvmStatic
    fun thumbnail(path: String, side: Int): ByteArray? {
        val context = appContext ?: return null
        if (side !in 32..512 || path.isEmpty()) return null
        val minAcceptable = (side * 0.72f).roundToInt()
        val uri = cachedOrLookupUri(context, path, isVideo = false) ?: return null
        return try {
            val bitmap = context.contentResolver.loadThumbnail(uri, Size(side, side), null)
            try {
                val longest = max(bitmap.width, bitmap.height)
                if (longest >= minAcceptable || !File(path).isFile) {
                    compressWebp(bitmap, side)
                } else {
                    null
                }
            } finally {
                bitmap.recycle()
            }
        } catch (_: Exception) {
            // Fall through to Rust's isolated image worker (e.g. stale MediaStore row or .nomedia).
            null
        }
    }

    /**
     * Fast video cover frame: uses MediaStore loadThumbnail first, falling back to
     * MediaMetadataRetriever when unavailable or undersized. Encoded as crisp WebP.
     */
    @JvmStatic
    fun videoFrame(path: String, side: Int): ByteArray? {
        val context = appContext ?: return null
        if (side !in 32..1024 || path.isEmpty()) return null
        val minAcceptable = (side * 0.72f).roundToInt()
        val uri = cachedOrLookupUri(context, path, isVideo = true)
        if (uri != null) {
            try {
                val bitmap = context.contentResolver.loadThumbnail(uri, Size(side, side), null)
                try {
                    if (max(bitmap.width, bitmap.height) >= minAcceptable) {
                        return compressWebp(bitmap, side)
                    }
                } finally {
                    bitmap.recycle()
                }
            } catch (_: Exception) {
                // Fall through to MediaMetadataRetriever.
            }
        }
        return VideoFrames.frame(path, side)
    }

    /**
     * Single-cursor MediaStore overview aggregation under [rootPrefix] for instant Home stats
     * without walking 30,000+ files over FUSE. Returns null when MediaStore has no entries for
     * the volume (e.g. unindexed USB drive), so Rust falls back cleanly to its bounded walk.
     */
    @JvmStatic
    @Suppress("DEPRECATION")
    fun mediaStatsPacked(rootPrefix: String): ByteArray? {
        val context = appContext ?: return null
        if (!StorageAccess.granted(context) || rootPrefix.isEmpty()) return null
        val normRoot = try { File(rootPrefix).canonicalPath } catch (_: Exception) { rootPrefix }.trimEnd('/')
        val prefix = "$normRoot/"
        val removed = liveRemovedSnapshot()
        val vaultCache = HashMap<String, Boolean>(16)
        val vaultMarkers = arrayOf("paranoic.vault", "vault.cryptomator", "masterkey.cryptomator")
        val uri = MediaStore.Files.getContentUri("external")
        val columns = arrayOf(
            MediaStore.Files.FileColumns.DATA,
            MediaStore.Files.FileColumns.SIZE,
            MediaStore.Files.FileColumns.DATE_MODIFIED,
            MediaStore.Files.FileColumns.MEDIA_TYPE,
        )
        val selection = "${MediaStore.Files.FileColumns.DATA} LIKE ? AND ${MediaStore.Files.FileColumns.SIZE} > 0"
        val args = arrayOf("$prefix%")

        val kindBytes = LongArray(6)
        val kindCounts = LongArray(6)
        var downloads = 0L
        val week = IntArray(7)
        val folders = HashMap<String, Long>(32)
        val nowMs = System.currentTimeMillis()
        val dayMs = 86_400_000L
        val todayStart = nowMs - (nowMs % dayMs)
        var seen = 0

        try {
            context.contentResolver.query(uri, columns, selection, args, null)?.use { c ->
                while (c.moveToNext()) {
                    val path = c.getString(0) ?: continue
                    if (!path.startsWith(prefix)) continue
                    if (removed.contains(path)) continue
                    val relative = path.substring(prefix.length)
                    if (relative.isEmpty()) continue
                    if (relative.startsWith(".") || relative.contains("/.")) continue
                    val lower = relative.lowercase()
                    if (lower.startsWith("android/data/") || lower.startsWith("android/obb/")) continue
                    if (isInsideVaultDir(normRoot, relative, vaultCache, vaultMarkers)) continue

                    val size = c.getLong(1).coerceAtLeast(0L)
                    val modifiedMs = c.getLong(2).coerceAtLeast(0L) * 1000L
                    val mediaType = c.getInt(3)
                    seen++

                    val slash = relative.indexOf('/')
                    if (slash > 0) {
                        val top = relative.substring(0, slash)
                        folders[top] = (folders[top] ?: 0L) + size
                        val lastSlash = relative.lastIndexOf('/')
                        if (lastSlash > 0) {
                            val parentLower = lower.substring(0, lastSlash)
                            if (parentLower == "download" || parentLower == "downloads"
                                || parentLower.startsWith("download/") || parentLower.startsWith("downloads/")
                                || parentLower.contains("/download/") || parentLower.contains("/downloads/")
                                || parentLower.endsWith("/download") || parentLower.endsWith("/downloads")
                            ) {
                                downloads++
                            }
                        }
                    }

                    val ext = relative.substringAfterLast('.', "").lowercase()
                    val kind = when (mediaType) {
                        MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE -> 0
                        MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO -> 1
                        MediaStore.Files.FileColumns.MEDIA_TYPE_AUDIO -> 2
                        else -> when {
                            ext in docExt -> 3
                            ext in archiveExt -> 4
                            else -> 5
                        }
                    }
                    kindBytes[kind] += size
                    kindCounts[kind] += 1

                    if (modifiedMs > 0L && modifiedMs + 6 * dayMs >= todayStart) {
                        val fileDay = modifiedMs - (modifiedMs % dayMs)
                        val back = ((todayStart - fileDay) / dayMs).toInt()
                        if (back in 0..6) week[6 - back]++
                    }
                }
            }
        } catch (_: Exception) {
            return null
        }

        if (seen == 0) return null

        val topFolders = folders.entries
            .sortedWith(compareByDescending<Map.Entry<String, Long>> { it.value }.thenBy { it.key })
            .take(20)

        val out = ByteArrayOutputStream(256 + topFolders.size * 48)
        for (b in kindBytes) writeU64(out, b)
        for (cnt in kindCounts) writeU64(out, cnt)
        writeU64(out, downloads)
        for (w in week) writeU32(out, w)
        writeU16(out, topFolders.size)
        for ((name, bytes) in topFolders) {
            writeString(out, name)
            writeU64(out, bytes)
        }
        return out.toByteArray()
    }

    @Suppress("DEPRECATION")
    private fun cachedOrLookupUri(context: Context, path: String, isVideo: Boolean): Uri? {
        synchronized(uriCache) { uriCache[path] }?.let { return it }
        val table = if (isVideo) MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        else MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        val cols = arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.VOLUME_NAME)
        val found = try {
            context.contentResolver.query(table, cols, "${MediaStore.MediaColumns.DATA} = ?", arrayOf(path), null)?.use { c ->
                if (!c.moveToFirst()) return@use null
                val id = c.getLong(0)
                val vol = c.getString(1) ?: MediaStore.VOLUME_EXTERNAL
                val base = if (isVideo) MediaStore.Video.Media.getContentUri(vol) else MediaStore.Images.Media.getContentUri(vol)
                ContentUris.withAppendedId(base, id)
            }
        } catch (_: Exception) {
            null
        }
        if (found != null) synchronized(uriCache) { uriCache[path] = found }
        return found
    }

    @Suppress("DEPRECATION")
    internal fun compressWebp(bitmap: Bitmap, maxSide: Int): ByteArray? {
        val longest = max(bitmap.width, bitmap.height)
        val scaled = if (longest > maxSide && bitmap.width > 0 && bitmap.height > 0) {
            val ratio = maxSide.toFloat() / longest.toFloat()
            Bitmap.createScaledBitmap(
                bitmap,
                (bitmap.width * ratio).roundToInt().coerceAtLeast(1),
                (bitmap.height * ratio).roundToInt().coerceAtLeast(1),
                true,
            )
        } else {
            bitmap
        }
        return try {
            val out = ByteArrayOutputStream(16 * 1024)
            if (scaled.compress(Bitmap.CompressFormat.WEBP_LOSSY, 90, out)) out.toByteArray() else null
        } finally {
            if (scaled !== bitmap) scaled.recycle()
        }
    }

    private data class PackedRow(val path: String, val size: Long, val modifiedMs: Long, val durationMs: Long, val kind: Int)

    private fun writeU16(out: ByteArrayOutputStream, v: Int) {
        out.write(v and 0xFF)
        out.write((v ushr 8) and 0xFF)
    }

    private fun writeU32(out: ByteArrayOutputStream, v: Int) {
        out.write(v and 0xFF)
        out.write((v ushr 8) and 0xFF)
        out.write((v ushr 16) and 0xFF)
        out.write((v ushr 24) and 0xFF)
    }

    private fun writeU64(out: ByteArrayOutputStream, v: Long) {
        for (i in 0 until 8) out.write(((v ushr (i * 8)) and 0xFFL).toInt())
    }

    private fun writeString(out: ByteArrayOutputStream, s: String) {
        val bytes = s.toByteArray(Charsets.UTF_8)
        val len = bytes.size.coerceAtMost(0xFFFF)
        writeU16(out, len)
        out.write(bytes, 0, len)
    }
}
