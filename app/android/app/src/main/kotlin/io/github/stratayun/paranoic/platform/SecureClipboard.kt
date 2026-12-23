package io.github.stratayun.paranoic.platform

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import java.security.MessageDigest

/**
 * Sensitive clipboard helper:
 * - Marks copied secrets (recovery key, QR transfer key) with `ClipDescription.EXTRA_IS_SENSITIVE = true`
 *   (always available on Android 14+ / minSdk 34) so system clipboard previews and keyboard history hide them.
 * - Never retains the plaintext secret in memory; keeps only a SHA-256 digest to avoid wiping unrelated
 *   content the user copied later.
 * - Automatically clears the clipboard after [ttlMs] (default 60 s) and immediately on Quick Lock.
 */
object SecureClipboard {
    private const val LABEL = "paranoic-secret"
    private val mainHandler = Handler(Looper.getMainLooper())

    private var generation = 0L
    private var lastDigest: ByteArray? = null
    private var pendingClear: Runnable? = null

    private fun sha256(text: String): ByteArray =
        MessageDigest.getInstance("SHA-256").digest(text.toByteArray(Charsets.UTF_8))

    @Synchronized
    fun copySensitive(context: Context, text: String, ttlMs: Long = 60_000L): Boolean {
        val appContext = context.applicationContext
        val cm = appContext.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return false
        val clip = ClipData.newPlainText(LABEL, text)
        val extras = PersistableBundle().apply {
            putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
        }
        clip.description.extras = extras
        cm.setPrimaryClip(clip)

        pendingClear?.let { mainHandler.removeCallbacks(it) }
        lastDigest?.fill(0)
        lastDigest = sha256(text)
        val gen = ++generation
        val clampedTtl = ttlMs.coerceIn(5_000L, 120_000L)
        val task = Runnable { clearIfMine(appContext, gen) }
        pendingClear = task
        mainHandler.postDelayed(task, clampedTtl)
        return true
    }

    @Synchronized
    fun clearIfMine(context: Context, expectedGeneration: Long? = null) {
        if (expectedGeneration != null && expectedGeneration != generation) return
        val digest = lastDigest ?: return
        pendingClear?.let { mainHandler.removeCallbacks(it) }
        pendingClear = null
        lastDigest = null
        try {
            val cm = context.applicationContext.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
            val clip = cm?.primaryClip
            val isMineByLabel = clip?.description?.label?.toString() == LABEL
            val isMineByHash = if (clip != null && clip.itemCount > 0) {
                val current = clip.getItemAt(0)?.text?.toString()
                current != null && MessageDigest.isEqual(sha256(current), digest)
            } else {
                false
            }
            if (isMineByLabel || isMineByHash) {
                cm?.clearPrimaryClip()
            }
        } catch (_: Throwable) {
            // Clipboard access can fail in rare background/OEM states; best-effort cleanup.
        } finally {
            digest.fill(0)
        }
    }
}
