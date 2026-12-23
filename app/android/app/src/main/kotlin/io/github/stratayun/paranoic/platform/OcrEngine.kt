package io.github.stratayun.paranoic.platform

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import com.googlecode.tesseract.android.TessBaseAPI
import java.io.File
import java.util.concurrent.Executors

/**
 * 100% offline on-device OCR via Tesseract4Android (Apache-2.0, zero network).
 *
 * Bundled LSTM models (`rus.traineddata`, `eng.traineddata`) are unpacked once into
 * `noBackupFilesDir/ocr/tessdata`. Page images are decoded strictly in RAM and recycled immediately.
 */
object OcrEngine {
    private const val MAX_INPUT_BYTES = 24 * 1024 * 1024
    private const val MAX_IMAGE_DIM = 2400
    private val ALLOWED_LANGS = setOf("rus+eng", "rus", "eng")
    private val executor = Executors.newSingleThreadExecutor()

    fun recognizeAsync(
        context: Context,
        imageBytes: ByteArray,
        languages: String,
        callback: (String?) -> Unit,
    ) {
        val appContext = context.applicationContext
        val lang = if (languages in ALLOWED_LANGS) languages else "rus+eng"
        executor.execute {
            val text = try {
                recognizeSync(appContext, imageBytes, lang)
            } catch (t: Throwable) {
                NativeDiagnostics.record("ocr", "OCR_FAIL", t.message ?: t.javaClass.simpleName)
                null
            }
            callback(text)
        }
    }

    private fun ensureTessdata(context: Context, languages: String): File? {
        val needed = languages.split('+').map { "$it.traineddata" }
        val baseDir = File(context.noBackupFilesDir, "ocr")
        val tessDir = File(baseDir, "tessdata")
        if (!tessDir.exists() && !tessDir.mkdirs()) return null

        val assetManager = context.assets
        val bundled = try {
            assetManager.list("tessdata")?.toSet() ?: emptySet()
        } catch (_: Throwable) {
            emptySet()
        }

        for (fileName in needed) {
            val target = File(tessDir, fileName)
            if (target.isFile && target.length() > 100_000L) continue
            if (fileName !in bundled) return null
            val tmp = File(tessDir, "$fileName.part")
            try {
                assetManager.open("tessdata/$fileName").use { input ->
                    tmp.outputStream().use { output -> input.copyTo(output) }
                }
                if (target.exists()) target.delete()
                if (!tmp.renameTo(target)) {
                    tmp.delete()
                    return null
                }
            } catch (_: Throwable) {
                tmp.delete()
                return null
            }
        }
        return baseDir
    }

    private fun decodeBounded(bytes: ByteArray): Bitmap? {
        if (bytes.isEmpty() || bytes.size > MAX_INPUT_BYTES) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sample = 1
        var w = bounds.outWidth
        var h = bounds.outHeight
        while (w > MAX_IMAGE_DIM || h > MAX_IMAGE_DIM) {
            sample *= 2
            w /= 2
            h /= 2
        }
        val opts = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
    }

    private fun recognizeSync(context: Context, imageBytes: ByteArray, languages: String): String? {
        val dataDir = ensureTessdata(context, languages) ?: return null
        val bitmap = decodeBounded(imageBytes) ?: return null
        val tess = TessBaseAPI()
        return try {
            if (!tess.init(dataDir.absolutePath, languages, TessBaseAPI.OEM_LSTM_ONLY)) {
                return null
            }
            tess.setPageSegMode(TessBaseAPI.PageSegMode.PSM_AUTO)
            tess.setImage(bitmap)
            (tess.getUTF8Text() ?: "").trim()
        } finally {
            try { tess.recycle() } catch (_: Throwable) { }
            try { bitmap.recycle() } catch (_: Throwable) { }
        }
    }
}
