package io.github.stratayun.paranoic.platform

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Confirmed Quick Lock from outside the app's screen (the «folder open» notification).
 *
 * Rules:
 * 1. Immediately revokes biometric permits, cancels active biometric prompts, and revokes OpenWith grants.
 * 2. Calls Rust directly via JNI (`RustKeys.emergencyLockAll()`) so secrets lock even if Flutter is suspended.
 * 3. Requests Flutter UI lock confirmation (`onLockRequested`) when attached.
 * 4. Updates `ShadeNotice` and shows success feedback ONLY after Rust confirms lock completion;
 *    on error, keeps UI locked and alerts the user to re-check.
 */
object LockController {
    @Volatile
    var onLockRequested: (((Boolean) -> Unit) -> Unit)? = null

    @Volatile
    var onCancelPrompts: (() -> Unit)? = null

    private val mainHandler = Handler(Looper.getMainLooper())

    fun triggerLock(
        context: Context,
        successMessage: String,
        failMessage: String = "Не удалось подтвердить блокировку — проверьте приложение",
    ) {
        val appContext = context.applicationContext
        // Step 1: immediately revoke biometric permits, cancel active prompts, close SAF streams,
        // clear sensitive clipboard & hygiene cache, and revoke OpenWith grants.
        RustKeys.revoke()
        VaultBiometrics.bumpLockGeneration()
        SafBridge.closeAllReadSessions()
        SmartHygieneAnalyzer.clearCache()
        SecureClipboard.clearIfMine(appContext)
        OpenWithProvider.revokeAll(appContext)
        onCancelPrompts?.let { cancel ->
            mainHandler.post { try { cancel() } catch (_: Throwable) { } }
        }

        // Step 2: lock Rust core directly via JNI, independent of Flutter readiness.
        // Require explicit positive confirmation (`rustRc > 0`) when the app is active;
        // if Flutter is not attached AND `rustRc == 0`, this is a fresh process woken by a stale
        // ongoing notification after OS process death (zero RAM keys exist), so dismiss it cleanly.
        val rustRc = try {
            RustKeys.emergencyLockAll()
        } catch (_: Throwable) {
            -1
        }
        val listener = onLockRequested
        val rustConfirmed = rustRc > 0 || (rustRc == 0 && listener == null)

        val finished = AtomicBoolean(false)
        fun complete(confirmed: Boolean) {
            if (!finished.compareAndSet(false, true)) return
            mainHandler.post {
                if (confirmed) {
                    ShadeNotice.foldersClosed(appContext)
                }
                val text = if (confirmed) successMessage else failMessage
                try {
                    Toast.makeText(appContext, text, Toast.LENGTH_SHORT).show()
                } catch (_: Exception) {
                }
            }
        }

        if (listener == null) {
            // Flutter UI is not attached: Rust confirmation is authoritative.
            complete(rustConfirmed)
            return
        }

        // Step 3: ask Flutter to close protected screens, evict imageCache, revoke MediaServer, and confirm.
        // If Flutter fails to confirm within 3 s, do NOT report success or dismiss the notice.
        mainHandler.postDelayed({ complete(false) }, 3_000L)
        mainHandler.post {
            try {
                listener { flutterConfirmed ->
                    complete(rustConfirmed && flutterConfirmed)
                }
            } catch (_: Throwable) {
                complete(false)
            }
        }
    }
}
