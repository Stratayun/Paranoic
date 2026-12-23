package io.github.stratayun.paranoic.platform

import android.app.ActivityManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.pdf.PdfDocument
import android.media.ExifInterface
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.media.MediaScannerConnection
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Local non-destructive media transformations for ordinary shared-storage files:
 * - Strip photo EXIF/GPS metadata into a clean sibling copy.
 * - Apply crop/rotate/mirror/brightness photo edits into a sibling copy without metadata.
 * - Lossless video trim and metadata-clean remux via MediaExtractor + MediaMuxer.
 * - Export annotated/reordered PDF copies from isolated-worker-rendered page PNGs.
 *
 * Never mutates or overwrites existing files, and never runs on vault content.
 */
object MediaTools {
    private val pool = Executors.newFixedThreadPool(2) { r ->
        Thread(r, "paranoic-media-tools").apply { isDaemon = true }
    }

    /** Device-calibrated bitmap memory ceiling. */
    private object MediaMemoryBudget {
        fun totalBudgetBytes(context: Context): Long {
            val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            val info = ActivityManager.MemoryInfo()
            if (am != null) {
                am.getMemoryInfo(info)
            }
            val totalMiB = info.totalMem / (1024L * 1024L)
            return when {
                totalMiB <= 0L -> 128L shl 20
                totalMiB <= 4096L -> 128L shl 20
                totalMiB <= 8192L -> 256L shl 20
                else -> 512L shl 20
            }
        }

        /** Single mutable software bitmap is capped at half the budget so transform buffers fit safely. */
        fun maxSingleBitmapBytes(context: Context): Long = totalBudgetBytes(context) / 2L

        fun checkDimensions(context: Context, width: Int, height: Int) {
            if (width <= 0 || height <= 0) return
            val pixels = width.toLong() * height.toLong()
            val bytes = pixels * 4L // ARGB_8888
            if (pixels <= 0L || bytes > maxSingleBitmapBytes(context)) {
                throw IllegalStateException("IMAGE_TOO_LARGE_FOR_MEMORY")
            }
        }
    }

    /**
     * Private registry of in-flight `.paranoic_tmp_*` files:
     * every temp file is registered before writing and cleaned up on startup if the app was killed
     * mid-operation, without ever touching unrelated user files.
     */
    private object TemporaryOperationManager {
        private const val REGISTRY_FILE = "media_temp_ops.json"
        private const val TEMP_PREFIX = ".paranoic_tmp_"
        private val lock = Any()

        data class TempHandle(val id: String, val file: File)

        private fun registryFile(context: Context): File = File(context.applicationContext.filesDir, REGISTRY_FILE)

        private fun readEntriesLocked(reg: File): MutableList<JSONObject> {
            if (!reg.isFile) return mutableListOf()
            return try {
                val arr = JSONArray(reg.readText())
                val out = ArrayList<JSONObject>(arr.length())
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i)
                    if (obj != null) out.add(obj)
                }
                out
            } catch (_: Exception) {
                mutableListOf()
            }
        }

        private fun writeEntriesLocked(reg: File, entries: List<JSONObject>) {
            try {
                val arr = JSONArray()
                for (e in entries) arr.put(e)
                val tmp = File(reg.parentFile, "$REGISTRY_FILE.tmp")
                tmp.writeText(arr.toString())
                if (!tmp.renameTo(reg)) {
                    Files.move(tmp.toPath(), reg.toPath(), StandardCopyOption.REPLACE_EXISTING)
                }
            } catch (_: Exception) {
                // Best-effort bookkeeping; never fail media export because of telemetry/journal IO.
            }
        }

        private val recoveryRan = AtomicBoolean(false)
        private val activeIds = ConcurrentHashMap.newKeySet<String>()

        fun begin(context: Context, dst: File, ext: String): TempHandle {
            val id = UUID.randomUUID().toString()
            val tmp = File(dst.parentFile, "${TEMP_PREFIX}${id}.$ext")
            activeIds.add(id)
            synchronized(lock) {
                val reg = registryFile(context)
                val entries = readEntriesLocked(reg)
                entries.add(
                    JSONObject().apply {
                        put("id", id)
                        put("tempPath", tmp.absolutePath)
                        put("destPath", dst.absolutePath)
                        put("createdMs", System.currentTimeMillis())
                    }
                )
                writeEntriesLocked(reg, entries)
            }
            return TempHandle(id, tmp)
        }

        fun finish(context: Context, handle: TempHandle) {
            activeIds.remove(handle.id)
            synchronized(lock) {
                val reg = registryFile(context)
                val entries = readEntriesLocked(reg)
                entries.removeAll { it.optString("id") == handle.id }
                writeEntriesLocked(reg, entries)
            }
        }

        fun recoverInterrupted(context: Context) {
            if (!recoveryRan.compareAndSet(false, true)) return
            val stalePaths = synchronized(lock) {
                val reg = registryFile(context)
                val entries = readEntriesLocked(reg)
                if (entries.isEmpty()) return
                val kept = ArrayList<JSONObject>()
                val paths = ArrayList<String>()
                for (obj in entries) {
                    val id = obj.optString("id")
                    if (id.isNotEmpty() && activeIds.contains(id)) {
                        kept.add(obj)
                    } else {
                        obj.optString("tempPath").takeIf(String::isNotEmpty)?.let(paths::add)
                    }
                }
                writeEntriesLocked(reg, kept)
                paths
            }
            for (path in stalePaths) {
                try {
                    val file = File(path)
                    if (file.name.startsWith(TEMP_PREFIX) && file.isFile) {
                        file.delete()
                    }
                } catch (_: Exception) {
                }
            }
        }
    }

    /** Cleans up any `.paranoic_tmp_*` files registered before an interrupted run. */
    fun recoverInterruptedOperations(context: Context) {
        val appContext = context.applicationContext
        pool.execute { TemporaryOperationManager.recoverInterrupted(appContext) }
    }

    fun runAsync(task: () -> String?, onResult: (String?, String?) -> Unit) {
        pool.execute {
            try {
                onResult(task(), null)
            } catch (e: Exception) {
                onResult(null, e.message ?: e.javaClass.simpleName)
            }
        }
    }

    private fun uniqueSibling(src: File, suffix: String, extOverride: String? = null): File {
        val parent = src.parentFile ?: throw IllegalArgumentException("no parent directory")
        val name = src.name
        val dot = name.lastIndexOf('.')
        val stem = if (dot > 0) name.substring(0, dot) else name
        val ext = extOverride ?: if (dot > 0 && dot < name.length - 1) name.substring(dot + 1) else "jpg"
        var candidate = File(parent, "${stem}_${suffix}.$ext")
        var n = 2
        while (candidate.exists()) {
            candidate = File(parent, "${stem}_${suffix}_$n.$ext")
            n++
        }
        return candidate
    }

    /**
     * Checks image bounds before allocating pixel memory, applies requested target downscale in the
     * decoder when [maxTargetSide] > 0, and lets ImageDecoder apply EXIF orientation.
     */
    private fun decodeUpright(context: Context, src: File, maxTargetSide: Int = 0): Bitmap {
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(src.absolutePath, opts)
        if (opts.outWidth > 0 && opts.outHeight > 0) {
            val (targetW, targetH) = scaledDimensions(opts.outWidth, opts.outHeight, maxTargetSide)
            MediaMemoryBudget.checkDimensions(context, targetW, targetH)
        }
        return ImageDecoder.decodeBitmap(ImageDecoder.createSource(src)) { decoder, info, _ ->
            val (targetW, targetH) = scaledDimensions(info.size.width, info.size.height, maxTargetSide)
            MediaMemoryBudget.checkDimensions(context, targetW, targetH)
            if (targetW != info.size.width || targetH != info.size.height) {
                decoder.setTargetSize(targetW, targetH)
            }
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.isMutableRequired = true
        }
    }

    private fun scaledDimensions(width: Int, height: Int, maxTargetSide: Int): Pair<Int, Int> {
        if (maxTargetSide <= 0 || width <= 0 || height <= 0) return width to height
        val longest = max(width, height)
        if (longest <= maxTargetSide) return width to height
        val scale = maxTargetSide.toDouble() / longest.toDouble()
        return max(1, (width * scale).roundToInt()) to max(1, (height * scale).roundToInt())
    }

    private fun saveBitmapClean(context: Context, bitmap: Bitmap, src: File, suffix: String): String {
        val ext = src.extension.lowercase()
        val keepPng = ext == "png" || (bitmap.hasAlpha() && ext != "jpg" && ext != "jpeg")
        val outExt = if (keepPng) "png" else "jpg"
        val dst = uniqueSibling(src, suffix, outExt)
        val temp = TemporaryOperationManager.begin(context, dst, outExt)
        val tmp = temp.file
        try {
            FileOutputStream(tmp).use { out ->
                val format = if (keepPng) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
                val quality = if (keepPng) 100 else 95
                if (!bitmap.compress(format, quality, out)) {
                    throw IllegalStateException("bitmap encode failed")
                }
                out.fd.sync()
            }
            if (dst.exists() || !tmp.renameTo(dst)) {
                throw IllegalStateException("cannot publish output file")
            }
        } catch (e: Exception) {
            tmp.delete()
            throw e
        } finally {
            TemporaryOperationManager.finish(context, temp)
        }
        MediaScannerConnection.scanFile(context, arrayOf(dst.absolutePath), null, null)
        return dst.name
    }

    /** Writes a clean metadata-free copy of a photo next to the original. */
    fun stripPhotoMetadata(context: Context, srcPath: String): String {
        val src = File(srcPath)
        if (!src.isFile) throw IllegalArgumentException("file not found")
        val bitmap = decodeUpright(context, src)
        try {
            return saveBitmapClean(context, bitmap, src, "clean")
        } finally {
            bitmap.recycle()
        }
    }

    /** Reads key EXIF tags (camera, date, GPS presence, artist, description) from a photo. */
    fun readPhotoMetadata(srcPath: String): Map<String, String> {
        val src = File(srcPath)
        if (!src.isFile) return emptyMap()
        return try {
            val exif = ExifInterface(src.absolutePath)
            val out = LinkedHashMap<String, String>()
            val make = exif.getAttribute(ExifInterface.TAG_MAKE)?.trim().orEmpty()
            val model = exif.getAttribute(ExifInterface.TAG_MODEL)?.trim().orEmpty()
            val camera = listOf(make, model).filter { it.isNotEmpty() }.joinToString(" ")
            if (camera.isNotEmpty()) out["camera"] = camera
            val date = exif.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL)?.trim()
                ?: exif.getAttribute(ExifInterface.TAG_DATETIME)?.trim()
            if (!date.isNullOrEmpty()) out["date"] = date
            val artist = exif.getAttribute(ExifInterface.TAG_ARTIST)?.trim()
            if (!artist.isNullOrEmpty()) out["author"] = artist
            val desc = exif.getAttribute(ExifInterface.TAG_IMAGE_DESCRIPTION)?.trim()
                ?: exif.getAttribute(ExifInterface.TAG_USER_COMMENT)?.trim()
            if (!desc.isNullOrEmpty()) out["description"] = desc
            val latLong = FloatArray(2)
            @Suppress("DEPRECATION")
            val hasLatLong = exif.getLatLong(latLong)
            if (hasLatLong) {
                val formatted = "%.5f, %.5f".format(java.util.Locale.US, latLong[0], latLong[1])
                out["gps"] = formatted
                out["place"] = formatted
            } else {
                val lat = exif.getAttribute(ExifInterface.TAG_GPS_LATITUDE)
                val lon = exif.getAttribute(ExifInterface.TAG_GPS_LONGITUDE)
                if (!lat.isNullOrEmpty() && !lon.isNullOrEmpty()) out["gps"] = "1"
            }
            out
        } catch (_: Exception) {
            emptyMap()
        }
    }

    private fun parseLatLon(raw: String): Pair<Double, Double>? {
        val parts = raw.trim().split(Regex("[,;\\s]+")).filter { it.isNotEmpty() }
        if (parts.size != 2) return null
        val lat = parts[0].toDoubleOrNull() ?: return null
        val lon = parts[1].toDoubleOrNull() ?: return null
        if (!lat.isFinite() || !lon.isFinite() || lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) return null
        return lat to lon
    }

    private fun toExifDms(value: Double): String {
        val absVal = kotlin.math.abs(value)
        val deg = absVal.toInt()
        val minDouble = (absVal - deg) * 60.0
        val min = minDouble.toInt()
        val secScaled = ((minDouble - min) * 60.0 * 10000.0).toLong()
        return "$deg/1,$min/1,$secScaled/10000"
    }

    /**
     * Writes a clean JPEG copy of a photo with all original EXIF/GPS stripped and only the
     * owner's custom tags (author, description, date, place) applied. Original file is untouched.
     */
    fun writePhotoMetadata(
        context: Context,
        srcPath: String,
        author: String,
        description: String,
        dateTime: String,
        place: String = "",
    ): String {
        val src = File(srcPath)
        if (!src.isFile) throw IllegalArgumentException("file not found")
        val bitmap = decodeUpright(context, src)
        val dst = uniqueSibling(src, "meta", "jpg")
        val temp = TemporaryOperationManager.begin(context, dst, "jpg")
        val tmp = temp.file
        try {
            FileOutputStream(tmp).use { out ->
                if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 95, out)) {
                    throw IllegalStateException("bitmap encode failed")
                }
                out.fd.sync()
            }
            val exif = ExifInterface(tmp.absolutePath)
            if (author.isNotBlank()) exif.setAttribute(ExifInterface.TAG_ARTIST, author.trim())
            if (description.isNotBlank()) {
                exif.setAttribute(ExifInterface.TAG_IMAGE_DESCRIPTION, description.trim())
                exif.setAttribute(ExifInterface.TAG_USER_COMMENT, description.trim())
            }
            if (dateTime.isNotBlank()) {
                exif.setAttribute(ExifInterface.TAG_DATETIME, dateTime.trim())
                exif.setAttribute(ExifInterface.TAG_DATETIME_ORIGINAL, dateTime.trim())
            }
            if (place.isNotBlank()) {
                val coords = parseLatLon(place)
                if (coords != null) {
                    exif.setAttribute(ExifInterface.TAG_GPS_LATITUDE, toExifDms(coords.first))
                    exif.setAttribute(ExifInterface.TAG_GPS_LATITUDE_REF, if (coords.first >= 0.0) "N" else "S")
                    exif.setAttribute(ExifInterface.TAG_GPS_LONGITUDE, toExifDms(coords.second))
                    exif.setAttribute(ExifInterface.TAG_GPS_LONGITUDE_REF, if (coords.second >= 0.0) "E" else "W")
                } else {
                    val combined = if (description.isNotBlank()) "${description.trim()} | ${place.trim()}" else place.trim()
                    exif.setAttribute(ExifInterface.TAG_USER_COMMENT, combined)
                }
            }
            exif.saveAttributes()
            if (dst.exists() || !tmp.renameTo(dst)) {
                throw IllegalStateException("cannot publish output file")
            }
            MediaScannerConnection.scanFile(context, arrayOf(dst.absolutePath), null, null)
            return dst.name
        } catch (e: Exception) {
            tmp.delete()
            throw e
        } finally {
            TemporaryOperationManager.finish(context, temp)
            bitmap.recycle()
        }
    }

    private fun copySafeExif(srcPath: String, dstPath: String) {
        try {
            val srcExif = ExifInterface(srcPath)
            val dstExif = ExifInterface(dstPath)
            val tags = arrayOf(
                ExifInterface.TAG_DATETIME,
                ExifInterface.TAG_DATETIME_ORIGINAL,
                ExifInterface.TAG_DATETIME_DIGITIZED,
                ExifInterface.TAG_MAKE,
                ExifInterface.TAG_MODEL,
                ExifInterface.TAG_ARTIST,
                ExifInterface.TAG_IMAGE_DESCRIPTION,
                ExifInterface.TAG_USER_COMMENT,
                ExifInterface.TAG_GPS_LATITUDE,
                ExifInterface.TAG_GPS_LATITUDE_REF,
                ExifInterface.TAG_GPS_LONGITUDE,
                ExifInterface.TAG_GPS_LONGITUDE_REF,
                ExifInterface.TAG_GPS_ALTITUDE,
                ExifInterface.TAG_GPS_ALTITUDE_REF,
                ExifInterface.TAG_GPS_TIMESTAMP,
                ExifInterface.TAG_GPS_DATESTAMP,
                ExifInterface.TAG_EXPOSURE_TIME,
                ExifInterface.TAG_F_NUMBER,
                "ISOSpeedRatings",
                ExifInterface.TAG_FOCAL_LENGTH,
            )
            var wrote = false
            for (tag in tags) {
                val value = srcExif.getAttribute(tag)
                if (!value.isNullOrEmpty()) {
                    dstExif.setAttribute(tag, value)
                    wrote = true
                }
            }
            if (wrote) {
                // decodeUpright already rotated pixels into upright orientation.
                dstExif.setAttribute(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL.toString())
                dstExif.saveAttributes()
            }
        } catch (_: Exception) {
            // Best effort: never fail photo save if source has non-EXIF format (e.g. PNG/WebP).
        }
    }

    /**
     * Applies photo edits (rotate, mirror, center crop, brightness, optional downscale to [maxSide],
     * JPEG [quality]) and saves either as a new sibling copy or atomically replacing the original.
     * Metadata is stripped by default ([stripMetadata] = true), or preserved when opted in.
     */
    fun editPhoto(
        context: Context,
        srcPath: String,
        aspectRatio: Double,
        quarterTurns: Int,
        mirror: Boolean,
        brightness: Double,
        maxSide: Int = 0,
        quality: Int = 92,
        stripMetadata: Boolean = true,
        replaceOriginal: Boolean = false,
    ): String {
        val src = File(srcPath)
        if (!src.isFile) throw IllegalArgumentException("file not found")
        var current = decodeUpright(context, src, if (aspectRatio <= 0.05) maxSide else 0)
        try {
            val turns = ((quarterTurns % 4) + 4) % 4
            if (turns != 0 || mirror) {
                val m = Matrix()
                if (mirror) m.postScale(-1f, 1f)
                if (turns != 0) m.postRotate((turns * 90).toFloat())
                val transformed = Bitmap.createBitmap(current, 0, 0, current.width, current.height, m, true)
                if (transformed !== current) {
                    current.recycle()
                    current = transformed
                }
            }
            if (aspectRatio > 0.05) {
                val w = current.width.toDouble()
                val h = current.height.toDouble()
                val currentRatio = w / h
                if (abs(currentRatio - aspectRatio) > 0.005) {
                    val cropW: Int
                    val cropH: Int
                    if (currentRatio > aspectRatio) {
                        cropH = current.height
                        cropW = max(1, min(current.width, (h * aspectRatio).roundToInt()))
                    } else {
                        cropW = current.width
                        cropH = max(1, min(current.height, (w / aspectRatio).roundToInt()))
                    }
                    val left = (current.width - cropW) / 2
                    val top = (current.height - cropH) / 2
                    val cropped = Bitmap.createBitmap(current, left, top, cropW, cropH)
                    if (cropped !== current) {
                        current.recycle()
                        current = cropped
                    }
                }
            }
            if (maxSide > 0) {
                val longest = max(current.width, current.height)
                if (longest > maxSide) {
                    val scale = maxSide.toDouble() / longest.toDouble()
                    val targetW = max(1, (current.width * scale).roundToInt())
                    val targetH = max(1, (current.height * scale).roundToInt())
                    val scaled = Bitmap.createScaledBitmap(current, targetW, targetH, true)
                    if (scaled !== current) {
                        current.recycle()
                        current = scaled
                    }
                }
            }
            if (abs(brightness) > 0.001) {
                val offset = (brightness * 90.0).toFloat()
                val out = Bitmap.createBitmap(current.width, current.height, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(out)
                val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
                paint.colorFilter = ColorMatrixColorFilter(
                    ColorMatrix(
                        floatArrayOf(
                            1f, 0f, 0f, 0f, offset,
                            0f, 1f, 0f, 0f, offset,
                            0f, 0f, 1f, 0f, offset,
                            0f, 0f, 0f, 1f, 0f,
                        )
                    )
                )
                canvas.drawBitmap(current, 0f, 0f, paint)
                current.recycle()
                current = out
            }

            val ext = src.extension.lowercase()
            val clampedQuality = quality.coerceIn(40, 100)
            val canReplaceInPlace = ext == "jpg" || ext == "jpeg" || ext == "png" || ext == "webp"
            val effectiveReplace = replaceOriginal && canReplaceInPlace
            val keepPng = (effectiveReplace && ext == "png") ||
                (!effectiveReplace && clampedQuality >= 92 && (ext == "png" || (current.hasAlpha() && ext != "jpg" && ext != "jpeg")))
            val keepWebp = effectiveReplace && ext == "webp"
            val outExt = when {
                keepPng -> "png"
                keepWebp -> "webp"
                else -> "jpg"
            }
            val format = when {
                keepPng -> Bitmap.CompressFormat.PNG
                keepWebp && clampedQuality >= 95 -> Bitmap.CompressFormat.WEBP_LOSSLESS
                keepWebp -> Bitmap.CompressFormat.WEBP_LOSSY
                else -> Bitmap.CompressFormat.JPEG
            }
            val dst = if (effectiveReplace) src else uniqueSibling(src, if (maxSide > 0) "small" else "правка", outExt)
            val temp = TemporaryOperationManager.begin(context, dst, outExt)
            val tmp = temp.file
            try {
                FileOutputStream(tmp).use { out ->
                    val q = if (keepPng) 100 else clampedQuality
                    if (!current.compress(format, q, out)) {
                        throw IllegalStateException("bitmap encode failed")
                    }
                    out.fd.sync()
                }
                if (!stripMetadata && !keepPng && !keepWebp) {
                    copySafeExif(src.absolutePath, tmp.absolutePath)
                }
                if (tmp.length() <= 0L) {
                    throw IllegalStateException("empty output file")
                }
                if (effectiveReplace) {
                    Files.move(tmp.toPath(), dst.toPath(), StandardCopyOption.REPLACE_EXISTING)
                } else if (dst.exists() || !tmp.renameTo(dst)) {
                    throw IllegalStateException("cannot publish output file")
                }
            } catch (e: Exception) {
                tmp.delete()
                throw e
            } finally {
                TemporaryOperationManager.finish(context, temp)
            }
            MediaScannerConnection.scanFile(context, arrayOf(dst.absolutePath), null, null)
            return dst.name
        } finally {
            current.recycle()
        }
    }

    /**
     * Lossless video trim (when [endMs] > [startMs]) or full metadata-clean remux (when [endMs] < 0)
     * into a sibling MP4 copy. Copies video/audio streams directly and omits GPS/location metadata.
     */
    fun trimOrCleanVideo(
        context: Context,
        srcPath: String,
        startMs: Long,
        endMs: Long,
        suffix: String,
    ): String {
        val src = File(srcPath)
        if (!src.isFile) throw IllegalArgumentException("file not found")
        val dst = uniqueSibling(src, suffix, "mp4")
        val temp = TemporaryOperationManager.begin(context, dst, "mp4")
        val tmp = temp.file
        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        try {
            extractor.setDataSource(src.absolutePath)
            val trackCount = extractor.trackCount
            val indexMap = HashMap<Int, Int>(trackCount)
            var maxBufSize = 256 * 1024
            var videoTrackIndex = -1
            muxer = MediaMuxer(tmp.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

            val rotation = readVideoRotation(src.absolutePath)
            if (rotation != 0) muxer.setOrientationHint(rotation)

            for (i in 0 until trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("video/") || mime.startsWith("audio/")) {
                    extractor.selectTrack(i)
                    val dstIndex = muxer.addTrack(format)
                    indexMap[i] = dstIndex
                    if (mime.startsWith("video/") && videoTrackIndex < 0) videoTrackIndex = i
                    if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                        val size = format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
                        if (size > maxBufSize) maxBufSize = size
                    }
                }
            }
            if (indexMap.isEmpty()) throw IllegalStateException("no supported video/audio tracks")

            muxer.start()
            muxerStarted = true

            val startUs = max(0L, startMs) * 1000L
            val endUs = if (endMs > startMs) endMs * 1000L else Long.MAX_VALUE
            if (startUs > 0L) {
                extractor.seekTo(startUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
            }

            val buffer = ByteBuffer.allocate(maxBufSize.coerceAtMost(8 * 1024 * 1024))
            val info = MediaCodec.BufferInfo()
            var basePtsUs = -1L
            val lastPtsByTrack = HashMap<Int, Long>(indexMap.size)
            while (true) {
                info.offset = 0
                info.size = extractor.readSampleData(buffer, 0)
                if (info.size < 0) break
                val sampleTimeUs = extractor.sampleTime
                if (sampleTimeUs < 0) break
                if (sampleTimeUs > endUs) break
                val trackIndex = extractor.sampleTrackIndex
                val dstTrack = indexMap[trackIndex]
                if (dstTrack != null) {
                    if (basePtsUs < 0L) basePtsUs = sampleTimeUs
                    var pts = max(0L, sampleTimeUs - basePtsUs)
                    val prev = lastPtsByTrack[dstTrack]
                    if (prev != null && pts < prev) pts = prev
                    lastPtsByTrack[dstTrack] = pts
                    info.presentationTimeUs = pts
                    info.flags = if ((extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                        MediaCodec.BUFFER_FLAG_KEY_FRAME
                    } else {
                        0
                    }
                    muxer.writeSampleData(dstTrack, buffer, info)
                }
                extractor.advance()
            }
            muxer.stop()
            muxerStarted = false
            muxer.release()
            muxer = null

            if (dst.exists() || !tmp.renameTo(dst)) {
                throw IllegalStateException("cannot publish output video")
            }
            MediaScannerConnection.scanFile(context, arrayOf(dst.absolutePath), null, null)
            return dst.name
        } catch (e: Exception) {
            try { if (muxerStarted) muxer?.stop() } catch (_: Exception) {}
            try { muxer?.release() } catch (_: Exception) {}
            tmp.delete()
            throw e
        } finally {
            TemporaryOperationManager.finish(context, temp)
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    private fun readVideoRotation(path: String): Int {
        val mmr = MediaMetadataRetriever()
        return try {
            mmr.setDataSource(path)
            mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
        } catch (_: Exception) {
            0
        } finally {
            try { mmr.release() } catch (_: Exception) {}
        }
    }

    /**
     * Builds a real multi-page PDF copy from isolated-worker-rendered page PNGs plus vector
     * pen/marker/signature strokes and sticky-note texts. Never replaces an existing file.
     */
    @Suppress("UNCHECKED_CAST")
    fun exportAnnotatedPdf(
        context: Context,
        srcPath: String,
        pages: List<Map<String, Any?>>,
    ): String {
        val src = File(srcPath)
        val dst = uniqueSibling(src, "правка", "pdf")
        val temp = TemporaryOperationManager.begin(context, dst, "pdf")
        val tmp = temp.file
        val doc = PdfDocument()
        try {
            pages.forEachIndexed { index, pageData ->
                val png = pageData["png"] as? ByteArray ?: throw IllegalArgumentException("missing page image")
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(png, 0, png.size, bounds)
                MediaMemoryBudget.checkDimensions(context, bounds.outWidth, bounds.outHeight)
                val bitmap = BitmapFactory.decodeByteArray(png, 0, png.size)
                    ?: throw IllegalStateException("invalid page PNG")
                try {
                    val pageW = 595 // A4 points (72 DPI)
                    val pageH = max(200, (pageW * (bitmap.height.toFloat() / max(1, bitmap.width))).roundToInt())
                    val pageInfo = PdfDocument.PageInfo.Builder(pageW, pageH, index + 1).create()
                    val page = doc.startPage(pageInfo)
                    val canvas = page.canvas
                    canvas.drawColor(Color.WHITE)
                    val dstRect = Rect(0, 0, pageW, pageH)
                    canvas.drawBitmap(bitmap, null, dstRect, Paint(Paint.FILTER_BITMAP_FLAG))

                    val strokes = pageData["strokes"] as? List<Map<String, Any?>> ?: emptyList()
                    for (stroke in strokes) {
                        val tool = stroke["tool"] as? String ?: "pen"
                        val pts = (stroke["points"] as? List<*>)?.mapNotNull { (it as? Number)?.toFloat() } ?: continue
                        if (pts.size < 2) continue
                        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                            style = Paint.Style.STROKE
                            strokeCap = Paint.Cap.ROUND
                            strokeJoin = Paint.Join.ROUND
                            when (tool) {
                                "marker" -> {
                                    color = Color.argb(0x66, 0xFF, 0xD5, 0x4F)
                                    strokeWidth = 14f
                                }
                                "sign" -> {
                                    color = Color.rgb(0x14, 0x2A, 0x5C)
                                    strokeWidth = 2.2f
                                }
                                else -> {
                                    color = Color.rgb(0x1E, 0x4E, 0x8C)
                                    strokeWidth = 2.0f
                                }
                            }
                        }
                        if (pts.size == 2) {
                            canvas.drawPoint(pts[0] * pageW, pts[1] * pageH, paint)
                        } else {
                            val path = Path()
                            path.moveTo(pts[0] * pageW, pts[1] * pageH)
                            var i = 2
                            while (i + 1 < pts.size) {
                                path.lineTo(pts[i] * pageW, pts[i + 1] * pageH)
                                i += 2
                            }
                            canvas.drawPath(path, paint)
                        }
                    }

                    val notes = pageData["notes"] as? List<Map<String, Any?>> ?: emptyList()
                    val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(0xFF, 0xE9, 0x8A) }
                    val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = Color.rgb(0x3A, 0x32, 0x20)
                        textSize = 10.5f
                    }
                    for (note in notes) {
                        val x = ((note["x"] as? Number)?.toFloat() ?: 0.1f) * pageW
                        val y = ((note["y"] as? Number)?.toFloat() ?: 0.1f) * pageH
                        val text = (note["text"] as? String)?.trim() ?: continue
                        if (text.isEmpty()) continue
                        val maxTextW = pageW * 0.42f
                        val lines = wrapText(text, textPaint, maxTextW)
                        val lineH = 13f
                        val boxW = (lines.maxOfOrNull { textPaint.measureText(it) } ?: 40f) + 12f
                        val boxH = lines.size * lineH + 8f
                        val clampedX = x.coerceIn(8f, max(8f, pageW - boxW - 8f))
                        val clampedY = y.coerceIn(8f, max(8f, pageH - boxH - 8f))
                        canvas.drawRoundRect(
                            RectF(clampedX, clampedY, clampedX + boxW, clampedY + boxH),
                            4f, 4f, bgPaint
                        )
                        lines.forEachIndexed { li, line ->
                            canvas.drawText(line, clampedX + 6f, clampedY + 13f + li * lineH, textPaint)
                        }
                    }

                    doc.finishPage(page)
                } finally {
                    bitmap.recycle()
                }
            }
            FileOutputStream(tmp).use { out ->
                doc.writeTo(out)
                out.fd.sync()
            }
            if (dst.exists() || !tmp.renameTo(dst)) {
                throw IllegalStateException("cannot publish output PDF")
            }
            MediaScannerConnection.scanFile(context, arrayOf(dst.absolutePath), null, null)
            return dst.name
        } catch (e: Exception) {
            tmp.delete()
            throw e
        } finally {
            TemporaryOperationManager.finish(context, temp)
            doc.close()
        }
    }

    private fun wrapText(text: String, paint: Paint, maxWidth: Float): List<String> {
        val result = ArrayList<String>()
        for (paragraph in text.split('\n')) {
            val words = paragraph.split(' ')
            val line = StringBuilder()
            for (word in words) {
                val candidate = if (line.isEmpty()) word else "$line $word"
                if (paint.measureText(candidate) <= maxWidth || line.isEmpty()) {
                    line.clear()
                    line.append(candidate)
                } else {
                    result.add(line.toString())
                    line.clear()
                    line.append(word)
                }
            }
            if (line.isNotEmpty()) result.add(line.toString())
        }
        return if (result.isEmpty()) listOf(text) else result
    }
}
