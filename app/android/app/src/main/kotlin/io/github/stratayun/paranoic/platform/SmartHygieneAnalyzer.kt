package io.github.stratayun.paranoic.platform

import android.content.Context
import android.media.ExifInterface
import android.provider.MediaStore
import java.io.File
import java.io.RandomAccessFile
import java.security.MessageDigest
import java.util.LinkedHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

/**
 * Fast, privacy-first Android storage & private hygiene analyzer.
 *
 * Uses a single MediaStore.Files cursor (~40-100ms instead of multi-second FUSE walks),
 * strictly skips `.Trash-Paranoic`, `.pfm-trash`, hidden dot-folders, `Android/data|obb`,
 * and encrypted vaults (`paranoic.vault`, `vault.cryptomator`, `masterkey.cryptomator`).
 *
 * Rules:
 * - Independent Quick vs Deep budgets on MediaStore rows, opened sample files, sample bytes read,
 *   full-hash file count, full-hash bytes read, and continuous wall time.
 * - Explicit `partial` flag set whenever any budget or cap is reached.
 * - Cooperative cancellation (`cancelScan`) + small-batch yielding so 20 000 same-size files
 *   cannot stall the device.
 * - Bounded in-session hash cache skips unchanged files on subsequent / Deep scans.
 * - Deduplicated `reclaimableBytes` by unique path across overlapping categories.
 * - Includes full `sha256` on every duplicate entry so Rust re-verifies before deleting.
 */
object SmartHygieneAnalyzer {
    private val pool = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "paranoic-hygiene").apply { isDaemon = true }
    }

    private val activeScanId = AtomicLong(0L)

    private const val LARGE_MIN_BYTES = 30L * 1024L * 1024L
    private const val DUP_MIN_BYTES = 16L * 1024L
    private const val DUP_MAX_FILE_BYTES = 256L * 1024L * 1024L
    private const val SAMPLE_BYTES_PER_END = 16 * 1024
    private const val OLD_DOWNLOAD_MS = 30L * 86_400_000L
    private const val CACHE_MAX_ENTRIES = 8_000

    private data class ScanBudget(
        val maxRows: Int,
        val maxSampleOpens: Int,
        val maxSampleBytes: Long,
        val maxFullHashFiles: Int,
        val maxFullHashBytes: Long,
        val maxWallTimeMs: Long,
        val maxDupGroups: Int,
        val exifMaxPhotos: Int,
    )

    private val quickBudget = ScanBudget(
        maxRows = 40_000,
        maxSampleOpens = 600,
        maxSampleBytes = 32L * 1024L * 1024L,
        maxFullHashFiles = 180,
        maxFullHashBytes = 256L * 1024L * 1024L,
        maxWallTimeMs = 8_000L,
        maxDupGroups = 40,
        exifMaxPhotos = 160,
    )

    private val deepBudget = ScanBudget(
        maxRows = 150_000,
        maxSampleOpens = 4_000,
        maxSampleBytes = 192L * 1024L * 1024L,
        maxFullHashFiles = 1_200,
        maxFullHashBytes = 2L * 1024L * 1024L * 1024L,
        maxWallTimeMs = 45_000L,
        maxDupGroups = 200,
        exifMaxPhotos = 500,
    )

    private data class CachedHashes(
        val rootTag: String,
        var sample: String? = null,
        var fullSha256: String? = null,
    )

    private val cacheLock = Any()
    private var sessionSalt: ByteArray = freshSalt()

    private val hashCache: MutableMap<String, CachedHashes> =
        object : LinkedHashMap<String, CachedHashes>(256, 0.75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, CachedHashes>?): Boolean =
                size > CACHE_MAX_ENTRIES
        }

    private fun freshSalt(): ByteArray = ByteArray(32).also { java.security.SecureRandom().nextBytes(it) }

    private fun opaqueDigest(vararg parts: String): String {
        val md = MessageDigest.getInstance("SHA-256")
        val salt = synchronized(cacheLock) { sessionSalt }
        md.update(salt)
        for (p in parts) {
            md.update(0.toByte())
            md.update(p.toByteArray(Charsets.UTF_8))
        }
        return bytesToHex(md.digest())
    }

    /** Clears all cached digests and rotates the session salt (called on Quick Lock & memory pressure). */
    fun clearCache() {
        synchronized(cacheLock) {
            hashCache.clear()
            sessionSalt = freshSalt()
        }
    }

    /** Evicts cached digests belonging to a disconnected or wiped drive root. */
    fun evictRoot(rootPrefix: String) {
        if (rootPrefix.isBlank()) return
        val norm = try { File(rootPrefix).canonicalPath } catch (_: Exception) { rootPrefix }.trimEnd('/')
        synchronized(cacheLock) {
            val tag = opaqueDigest("root", norm)
            val it = hashCache.entries.iterator()
            while (it.hasNext()) {
                if (it.next().value.rootTag == tag) it.remove()
            }
        }
    }

    private val vaultMarkers = arrayOf("paranoic.vault", "vault.cryptomator", "masterkey.cryptomator")
    private val apkExts = hashSetOf("apk", "apks", "xapk", "aab")
    private val junkExts = hashSetOf("tmp", "temp", "log", "bak", "old", "crdownload", "part")
    private val exifExts = hashSetOf("jpg", "jpeg", "heic", "heif", "webp")

    private data class Candidate(
        val absPath: String,
        val relPath: String,
        val name: String,
        val bytes: Long,
        val modifiedMs: Long,
        val mediaType: Int,
    ) {
        fun opaqueKey(): String = opaqueDigest("entry", absPath, bytes.toString(), modifiedMs.toString())
    }

    private data class DuplicateGroupResult(
        val sha256: String,
        val items: List<Candidate>,
    )

    fun cancelScan() {
        activeScanId.incrementAndGet()
    }

    fun scanAsync(
        context: Context,
        rootPrefix: String,
        deep: Boolean = false,
        callback: (Map<String, Any>) -> Unit,
    ) {
        val appCtx = context.applicationContext
        val myScanId = activeScanId.incrementAndGet()
        pool.execute {
            val result = try {
                scan(appCtx, rootPrefix, deep, myScanId)
            } catch (e: Exception) {
                NativeDiagnostics.record("hygiene", "HYGIENE_SCAN_ERR", "Smart hygiene scan failed", throwable = e)
                emptyFailure(deep = deep, cancelled = activeScanId.get() != myScanId)
            }
            callback(result)
        }
    }

    private fun emptyFailure(deep: Boolean, cancelled: Boolean): Map<String, Any> = mapOf(
        "ok" to false,
        "cancelled" to cancelled,
        "partial" to false,
        "deep" to deep,
        "scanMs" to 0L,
        "scannedCount" to 0,
        "reclaimableBytes" to 0L,
        "duplicates" to emptyList<List<Map<String, Any>>>(),
        "largeFiles" to emptyList<Map<String, Any>>(),
        "apks" to emptyList<Map<String, Any>>(),
        "screenshots" to emptyList<Map<String, Any>>(),
        "oldDownloads" to emptyList<Map<String, Any>>(),
        "junkFiles" to emptyList<Map<String, Any>>(),
        "gpsPhotos" to emptyList<Map<String, Any>>(),
    )

    @Suppress("DEPRECATION")
    private fun scan(
        context: Context,
        rootPrefix: String,
        deep: Boolean,
        myScanId: Long,
    ): Map<String, Any> {
        val startMs = System.currentTimeMillis()
        val budget = if (deep) deepBudget else quickBudget
        fun isCancelled(): Boolean = activeScanId.get() != myScanId
        fun timeExceeded(): Boolean = (System.currentTimeMillis() - startMs) >= budget.maxWallTimeMs

        if (!StorageAccess.granted(context) || rootPrefix.isBlank()) {
            return emptyFailure(deep = deep, cancelled = false)
        }

        val normRoot = try {
            File(rootPrefix).canonicalPath
        } catch (_: Exception) {
            rootPrefix
        }.trimEnd('/')
        val prefix = "$normRoot/"
        val uri = MediaStore.Files.getContentUri("external")
        val columns = arrayOf(
            MediaStore.Files.FileColumns.DATA,
            MediaStore.Files.FileColumns.SIZE,
            MediaStore.Files.FileColumns.DATE_MODIFIED,
            MediaStore.Files.FileColumns.MEDIA_TYPE,
        )
        val selection = "${MediaStore.Files.FileColumns.DATA} LIKE ? AND ${MediaStore.Files.FileColumns.SIZE} > 0"
        val args = arrayOf("$prefix%")

        val vaultCache = HashMap<String, Boolean>(64)
        val bySize = HashMap<Long, ArrayList<Candidate>>(512)
        val large = ArrayList<Candidate>(64)
        val apks = ArrayList<Candidate>(32)
        val screenshots = ArrayList<Candidate>(128)
        val oldDownloads = ArrayList<Candidate>(64)
        val junk = ArrayList<Candidate>(32)
        val recentPhotos = ArrayList<Candidate>(budget.exifMaxPhotos)
        val nowMs = System.currentTimeMillis()
        var totalScanned = 0
        var partial = false

        context.contentResolver.query(
            uri, columns, selection, args, "${MediaStore.Files.FileColumns.DATE_MODIFIED} DESC"
        )?.use { c ->
            while (c.moveToNext()) {
                if (isCancelled()) return emptyFailure(deep = deep, cancelled = true)
                if (totalScanned >= budget.maxRows || timeExceeded()) {
                    partial = true
                    break
                }
                val absPath = c.getString(0) ?: continue
                if (!absPath.startsWith(prefix)) continue
                val relPath = absPath.substring(prefix.length)
                if (relPath.isEmpty() || relPath.startsWith(".") || relPath.contains("/.")) continue
                val lower = relPath.lowercase()
                if (lower.startsWith("android/data/") || lower.startsWith("android/obb/")) continue
                if (isInsideVault(normRoot, relPath, vaultCache)) continue

                val bytes = c.getLong(1).coerceAtLeast(0L)
                if (bytes <= 0L) continue
                val modifiedMs = c.getLong(2).coerceAtLeast(0L) * 1000L
                val mediaType = c.getInt(3)
                val name = relPath.substringAfterLast('/')
                val ext = name.substringAfterLast('.', "").lowercase()

                totalScanned++
                val item = Candidate(absPath, relPath, name, bytes, modifiedMs, mediaType)

                // Exact duplicate pre-grouping by size (0 disk I/O!)
                if (bytes in DUP_MIN_BYTES..DUP_MAX_FILE_BYTES) {
                    bySize.getOrPut(bytes) { ArrayList(2) }.add(item)
                } else if (bytes > DUP_MAX_FILE_BYTES) {
                    partial = true
                }

                if (bytes >= LARGE_MIN_BYTES) {
                    large.add(item)
                }
                if (ext in apkExts) {
                    apks.add(item)
                }
                if (mediaType == MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE &&
                    (lower.contains("screenshot") || lower.contains("скриншот"))
                ) {
                    screenshots.add(item)
                }
                if ((lower.startsWith("download/") || lower.startsWith("downloads/")) &&
                    modifiedMs > 0L && (nowMs - modifiedMs) > OLD_DOWNLOAD_MS
                ) {
                    oldDownloads.add(item)
                }
                if (ext in junkExts) {
                    junk.add(item)
                }
                if (mediaType == MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE &&
                    ext in exifExts &&
                    !lower.contains("screenshot")
                ) {
                    if (recentPhotos.size < budget.exifMaxPhotos) {
                        recentPhotos.add(item)
                    } else {
                        partial = true
                    }
                }
            }
        }

        // Phase 2: Bounded two-stage duplicate verification (sample -> full SHA-256)
        // Independent budgets prevent 20 000 same-size files from stalling disk I/O.
        val duplicateGroups = ArrayList<DuplicateGroupResult>(32)
        val sizeGroups = bySize.values
            .filter { it.size >= 2 }
            .sortedByDescending { it[0].bytes * (it.size - 1) }

        val rootTag = opaqueDigest("root", normRoot)
        var sampleOpens = 0
        var sampleBytesRead = 0L
        var fullHashFiles = 0
        var fullHashBytesRead = 0L
        var batchOps = 0

        outer@ for (group in sizeGroups) {
            if (isCancelled()) return emptyFailure(deep = deep, cancelled = true)
            if (sampleOpens >= budget.maxSampleOpens ||
                sampleBytesRead >= budget.maxSampleBytes ||
                fullHashFiles >= budget.maxFullHashFiles ||
                fullHashBytesRead >= budget.maxFullHashBytes ||
                timeExceeded()
            ) {
                partial = true
                break@outer
            }

            val bySample = HashMap<String, ArrayList<Candidate>>(group.size)
            for (cand in group) {
                if (isCancelled()) return emptyFailure(deep = deep, cancelled = true)
                if (++batchOps % 32 == 0) Thread.yield()

                val f = File(cand.absPath)
                if (!f.isFile || f.length() != cand.bytes) continue

                val key = cand.opaqueKey()
                val cachedSample = synchronized(cacheLock) { hashCache[key]?.sample }
                val sample = if (cachedSample != null) {
                    cachedSample
                } else {
                    if (sampleOpens >= budget.maxSampleOpens ||
                        sampleBytesRead >= budget.maxSampleBytes ||
                        timeExceeded()
                    ) {
                        partial = true
                        break@outer
                    }
                    sampleOpens++
                    val expectedSampleRead = minOf(cand.bytes, (SAMPLE_BYTES_PER_END * 2).toLong())
                    sampleBytesRead += expectedSampleRead
                    val computed = quickSampleHash(f, cand.bytes)
                    if (computed == null) {
                        partial = true
                        continue
                    }
                    synchronized(cacheLock) {
                        hashCache.getOrPut(key) { CachedHashes(rootTag) }.sample = computed
                    }
                    computed
                }
                bySample.getOrPut(sample) { ArrayList(2) }.add(cand)
            }

            for (sampleGroup in bySample.values) {
                if (sampleGroup.size < 2) continue
                val byFull = HashMap<String, ArrayList<Candidate>>(sampleGroup.size)
                for (cand in sampleGroup) {
                    if (isCancelled()) return emptyFailure(deep = deep, cancelled = true)
                    if (++batchOps % 16 == 0) Thread.yield()

                    val key = cand.opaqueKey()
                    val cachedFull = synchronized(cacheLock) { hashCache[key]?.fullSha256 }
                    val full = if (cachedFull != null) {
                        cachedFull
                    } else {
                        if (fullHashFiles >= budget.maxFullHashFiles ||
                            fullHashBytesRead + cand.bytes > budget.maxFullHashBytes ||
                            timeExceeded()
                        ) {
                            partial = true
                            break
                        }
                        fullHashFiles++
                        fullHashBytesRead += cand.bytes
                        val computed = fullSha256(File(cand.absPath), ::isCancelled, ::timeExceeded)
                        if (isCancelled()) return emptyFailure(deep = deep, cancelled = true)
                        if (computed == null) {
                            partial = true
                            continue
                        }
                        synchronized(cacheLock) {
                            hashCache.getOrPut(key) { CachedHashes(rootTag) }.fullSha256 = computed
                        }
                        computed
                    }
                    byFull.getOrPut(full) { ArrayList(2) }.add(cand)
                }
                for ((sha256, exact) in byFull) {
                    if (exact.size >= 2) {
                        // Canonical keeper order: oldest modifiedMs first, tie-break by relPath.
                        exact.sortWith(compareBy<Candidate>({ it.modifiedMs }, { it.relPath }))
                        duplicateGroups.add(DuplicateGroupResult(sha256, exact))
                    }
                }
            }
        }
        duplicateGroups.sortByDescending { it.items[0].bytes * (it.items.size - 1) }
        if (duplicateGroups.size > budget.maxDupGroups) {
            partial = true
        }
        val cappedDups = duplicateGroups.take(budget.maxDupGroups)

        // Phase 3: Privacy EXIF / GPS audit on recent photos
        val gpsPhotos = ArrayList<Map<String, Any>>(32)
        for (photo in recentPhotos) {
            if (isCancelled()) return emptyFailure(deep = deep, cancelled = true)
            if (timeExceeded()) {
                partial = true
                break
            }
            val f = File(photo.absPath)
            if (!f.isFile) continue
            try {
                val exif = ExifInterface(f.absolutePath)
                val lat = exif.getAttribute(ExifInterface.TAG_GPS_LATITUDE)
                val lon = exif.getAttribute(ExifInterface.TAG_GPS_LONGITUDE)
                if (!lat.isNullOrBlank() && !lon.isNullOrBlank()) {
                    val camera = exif.getAttribute(ExifInterface.TAG_MODEL)?.trim().orEmpty()
                    gpsPhotos.add(
                        mapOf(
                            "path" to photo.relPath,
                            "name" to photo.name,
                            "bytes" to photo.bytes,
                            "modifiedMs" to photo.modifiedMs,
                            "camera" to camera,
                        )
                    )
                }
            } catch (_: Exception) {
                // Skip unreadable EXIF headers cleanly.
            }
        }

        // Filter out any stale MediaStore rows in top lists before returning
        val cleanLarge = large.sortedByDescending { it.bytes }.filter { File(it.absPath).isFile }.take(80)
        val cleanApks = apks.sortedByDescending { it.bytes }.filter { File(it.absPath).isFile }.take(80)
        val cleanScreenshots = screenshots.sortedByDescending { it.modifiedMs }.filter { File(it.absPath).isFile }.take(120)
        val cleanDownloads = oldDownloads.sortedByDescending { it.bytes }.filter { File(it.absPath).isFile }.take(80)
        val cleanJunk = junk.sortedByDescending { it.bytes }.filter { File(it.absPath).isFile }.take(80)

        // Deduplicate reclaimable bytes across overlapping categories by unique path.
        val uniqueReclaimable = HashMap<String, Long>()
        for (g in cappedDups) {
            for (copy in g.items.drop(1)) {
                uniqueReclaimable.putIfAbsent(copy.relPath, copy.bytes)
            }
        }
        for (item in cleanApks) uniqueReclaimable.putIfAbsent(item.relPath, item.bytes)
        for (item in cleanJunk) uniqueReclaimable.putIfAbsent(item.relPath, item.bytes)
        for (item in cleanDownloads) uniqueReclaimable.putIfAbsent(item.relPath, item.bytes)
        val reclaimable = uniqueReclaimable.values.sum()

        val elapsedMs = (System.currentTimeMillis() - startMs).coerceAtLeast(1L)
        return mapOf(
            "ok" to true,
            "cancelled" to false,
            "partial" to partial,
            "deep" to deep,
            "scanMs" to elapsedMs,
            "scannedCount" to totalScanned,
            "reclaimableBytes" to reclaimable,
            "duplicates" to cappedDups.map { g -> g.items.map { item -> toMap(item, sha256 = g.sha256) } },
            "largeFiles" to cleanLarge.map { toMap(it) },
            "apks" to cleanApks.map { toMap(it) },
            "screenshots" to cleanScreenshots.map { toMap(it) },
            "oldDownloads" to cleanDownloads.map { toMap(it) },
            "junkFiles" to cleanJunk.map { toMap(it) },
            "gpsPhotos" to gpsPhotos,
        )
    }

    private fun toMap(c: Candidate, sha256: String = ""): Map<String, Any> {
        val m = HashMap<String, Any>(5)
        m["path"] = c.relPath
        m["name"] = c.name
        m["bytes"] = c.bytes
        m["modifiedMs"] = c.modifiedMs
        if (sha256.isNotEmpty()) m["sha256"] = sha256
        return m
    }

    private fun isInsideVault(root: String, relPath: String, cache: HashMap<String, Boolean>): Boolean {
        val lastSlash = relPath.lastIndexOf('/')
        if (lastSlash <= 0) return false
        val parent = relPath.substring(0, lastSlash)
        var cur = ""
        for (segment in parent.split('/')) {
            cur = if (cur.isEmpty()) segment else "$cur/$segment"
            val cached = cache[cur]
            if (cached != null) {
                if (cached) return true
                continue
            }
            val dir = File(root, cur)
            val isVault = vaultMarkers.any { File(dir, it).exists() }
            cache[cur] = isVault
            if (isVault) return true
        }
        return false
    }

    private fun quickSampleHash(file: File, size: Long): String? {
        return try {
            val md = MessageDigest.getInstance("SHA-256")
            val sample = SAMPLE_BYTES_PER_END
            val buf = ByteArray(sample)
            RandomAccessFile(file, "r").use { raf ->
                val headLen = minOf(size, sample.toLong()).toInt()
                raf.readFully(buf, 0, headLen)
                md.update(buf, 0, headLen)
                if (size > sample) {
                    val tailStart = maxOf(sample.toLong(), size - sample)
                    val tailLen = (size - tailStart).toInt()
                    raf.seek(tailStart)
                    raf.readFully(buf, 0, tailLen)
                    md.update(buf, 0, tailLen)
                }
            }
            bytesToHex(md.digest())
        } catch (_: Exception) {
            null
        }
    }

    private fun fullSha256(
        file: File,
        isCancelled: () -> Boolean,
        timeExceeded: () -> Boolean,
    ): String? {
        return try {
            val md = MessageDigest.getInstance("SHA-256")
            val buf = ByteArray(64 * 1024)
            var chunks = 0
            file.inputStream().use { input ->
                while (true) {
                    if (++chunks % 32 == 0 && (isCancelled() || timeExceeded())) return null
                    val n = input.read(buf)
                    if (n <= 0) break
                    md.update(buf, 0, n)
                }
            }
            bytesToHex(md.digest())
        } catch (_: Exception) {
            null
        }
    }

    private fun bytesToHex(bytes: ByteArray): String {
        val hex = CharArray(bytes.size * 2)
        val digits = "0123456789abcdef"
        for (i in bytes.indices) {
            val v = bytes[i].toInt() and 0xFF
            hex[i * 2] = digits[v ushr 4]
            hex[i * 2 + 1] = digits[v and 0x0F]
        }
        return String(hex)
    }
}
