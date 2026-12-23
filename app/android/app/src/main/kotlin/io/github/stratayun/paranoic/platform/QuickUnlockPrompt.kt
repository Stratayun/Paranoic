package io.github.stratayun.paranoic.platform

import android.app.Activity
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.CancellationSignal

/** Shows the system biometric prompt that grants the quick-unlock key one use. Only a yes/no reaches Dart. */
internal class QuickUnlockPrompt(private val activity: Activity) {
    private var signal: CancellationSignal? = null

    fun authorize(enabling: Boolean, title: String? = null, negative: String? = null, done: (Boolean) -> Unit) {
        val prepared = try { RustKeys.prepare(enabling) } catch (_: Exception) { return done(false) }
        val cancel = CancellationSignal().also { signal = it }
        var answered = false
        fun answer(ok: Boolean) { if (!answered) { answered = true; signal = null; done(ok) } }
        BiometricPrompt.Builder(activity)
            .setTitle(title ?: if (enabling) "Enable quick unlock" else "Unlock Paranoic")
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .setNegativeButton(negative ?: if (enabling) "Cancel" else "Use password", activity.mainExecutor) { _, _ -> answer(false) }
            .build()
            .authenticate(BiometricPrompt.CryptoObject(prepared.cipher), cancel, activity.mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                        val cipher = result.cryptoObject?.cipher
                        answer(cipher != null && RustKeys.authorize(prepared, cipher))
                    }
                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) { answer(false) }
                })
    }

    /**
     * Authorizes app-lock biometric unlock via hardware-backed `CryptoObject` and immediately stashes
     * a one-shot unlock token directly into Rust via JNI (`RustKeys.bioStashAppLockToken()`).
     */
    fun authorizeUnlock(title: String? = null, negative: String? = null, done: (String?) -> Unit) {
        authorize(enabling = false, title = title, negative = negative) { ok ->
            if (!ok) {
                done(null)
            } else {
                val token = try {
                    RustKeys.bioStashAppLockToken()
                } catch (_: Throwable) {
                    null
                }
                done(token?.takeIf { it.isNotEmpty() })
            }
        }
    }

    fun cancel() { signal?.cancel(); signal = null; RustKeys.revoke() }
}
