package io.github.stratayun.paranoic.platform

import android.app.Activity
import android.content.Context
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.CancellationSignal
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import java.io.File
import java.security.KeyStore
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicLong
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Per-vault biometric quick unlock backed by Android Keystore AES-256-GCM + BiometricPrompt CryptoObject.
 *
 * Security invariants:
 * - OFF by default; explicitly opted in per Paranoic vault by the user.
 * - Seals ONLY the 32-byte derived Paranoic slot KEK — never the user's password or keyfile,
 *   and never allocates immutable String copies of secrets in Kotlin/JVM.
 * - Dedicated Keystore alias (`paranoic-vault-bio-wrap-v1`) with `timeout = 0` (`AUTH_BIOMETRIC_STRONG`),
 *   so EVERY seal and EVERY unseal requires a fresh hardware-authenticated BiometricPrompt CryptoObject.
 * - `setInvalidatedByBiometricEnrollment(true)`: enrolling a new fingerprint permanently invalidates
 *   the key, automatically wipes all stored blobs, and forces password login.
 * - Vault identity hash is bound via GCM AAD (`paranoic/vault-bio/v2:$hash`) so one vault's blob cannot
 *   be transplanted to another, and legacy v1 blobs fail authentication cleanly.
 * - Changing the vault password (fresh salt) or rotating the master key cryptographically invalidates
 *   any previously sealed slot KEK.
 */
internal class VaultBiometrics(private val activity: Activity) {
    private var signal: CancellationSignal? = null

    companion object {
        private const val ALIAS = "paranoic-vault-bio-wrap-v1"
        private const val DIR_NAME = "vault_bio"
        private const val IV_LEN = 12
        private const val SECRET_LEN = 32
        private const val TAG_BITS = 128
        private const val BLOB_LEN = IV_LEN + SECRET_LEN + (TAG_BITS / 8)
        private val lockGeneration = AtomicLong(0L)

        /** Synchronously invalidates any in-flight biometric prompt when Quick Lock fires (M9). */
        fun bumpLockGeneration() {
            lockGeneration.incrementAndGet()
        }

        private fun keyStore(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

        private fun existingKey(): SecretKey? = keyStore().getKey(ALIAS, null) as? SecretKey

        private fun deleteKey() {
            try {
                val ks = keyStore()
                if (ks.containsAlias(ALIAS)) ks.deleteEntry(ALIAS)
            } catch (_: Exception) { }
        }

        private fun ensureKey(): SecretKey {
            existingKey()?.let { return it }
            val spec = KeyGenParameterSpec.Builder(
                ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setUserAuthenticationRequired(true)
                .setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
                .setInvalidatedByBiometricEnrollment(true)
                .setUnlockedDeviceRequired(true)
                .build()
            return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
                init(spec)
            }.generateKey()
        }

        private fun vaultHash(vaultKey: String): String {
            val digest = MessageDigest.getInstance("SHA-256").digest(vaultKey.toByteArray(Charsets.UTF_8))
            return digest.joinToString("") { "%02x".format(it) }
        }

        private fun aadFor(hash: String): ByteArray = "paranoic/vault-bio/v2:$hash".toByteArray(Charsets.UTF_8)

        private fun storeDir(context: Context): File = File(context.filesDir, DIR_NAME)

        private fun blobFile(context: Context, vaultKey: String): File =
            File(storeDir(context), "${vaultHash(vaultKey)}.bin")

        fun hasEnrollment(context: Context, vaultKey: String): Boolean {
            if (vaultKey.isEmpty()) return false
            val file = blobFile(context, vaultKey)
            if (!file.isFile || file.length() != BLOB_LEN.toLong()) return false
            return existingKey() != null
        }

        fun disable(context: Context, vaultKey: String) {
            if (vaultKey.isEmpty()) return
            try { blobFile(context, vaultKey).delete() } catch (_: Exception) { }
        }

        fun clearAll(context: Context) {
            try {
                storeDir(context).listFiles()?.forEach { it.delete() }
            } catch (_: Exception) { }
            deleteKey()
        }
    }

    fun enable(
        vaultKey: String,
        token: String,
        title: String,
        negative: String,
        done: (String) -> Unit,
    ) {
        if (vaultKey.isEmpty() || token.isEmpty()) {
            if (token.isNotEmpty()) try { RustKeys.bioDiscardKek(token) } catch (_: Throwable) { }
            return done("failed")
        }
        val cipher = try {
            val key = ensureKey()
            Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.ENCRYPT_MODE, key)
            }
        } catch (_: KeyPermanentlyInvalidatedException) {
            clearAll(activity)
            try {
                val key = ensureKey()
                Cipher.getInstance("AES/GCM/NoPadding").apply {
                    init(Cipher.ENCRYPT_MODE, key)
                }
            } catch (_: Exception) {
                try { RustKeys.bioDiscardKek(token) } catch (_: Throwable) { }
                return done("unavailable")
            }
        } catch (_: Exception) {
            try { RustKeys.bioDiscardKek(token) } catch (_: Throwable) { }
            return done("unavailable")
        }

        val hash = vaultHash(vaultKey)
        val capturedGen = lockGeneration.get()
        signal?.cancel()
        val cancel = CancellationSignal().also { signal = it }
        var answered = false
        fun answer(status: String) {
            if (!answered) {
                answered = true
                if (signal === cancel) signal = null
                if (status != "ok") {
                    try { RustKeys.bioDiscardKek(token) } catch (_: Throwable) { }
                }
                done(status)
            }
        }

        BiometricPrompt.Builder(activity)
            .setTitle(title)
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .setNegativeButton(negative, activity.mainExecutor) { _, _ -> answer("cancelled") }
            .build()
            .authenticate(
                BiometricPrompt.CryptoObject(cipher),
                cancel,
                activity.mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                        if (capturedGen != lockGeneration.get()) return answer("cancelled")
                        val authed = result.cryptoObject?.cipher ?: return answer("failed")
                        var secret: ByteArray? = null
                        try {
                            secret = RustKeys.bioTakeKek(token)
                            if (secret == null || secret.size != SECRET_LEN) return answer("failed")
                            authed.updateAAD(aadFor(hash))
                            val iv = authed.iv
                            if (iv == null || iv.size != IV_LEN) return answer("failed")
                            val ct = authed.doFinal(secret)
                            if (iv.size + ct.size != BLOB_LEN) return answer("failed")
                            val dir = storeDir(activity)
                            if (!dir.exists()) dir.mkdirs()
                            val target = File(dir, "$hash.bin")
                            val atomic = android.util.AtomicFile(target)
                            var stream: java.io.FileOutputStream? = null
                            try {
                                stream = atomic.startWrite()
                                stream.write(iv)
                                stream.write(ct)
                                stream.fd.sync()
                                atomic.finishWrite(stream)
                                stream = null
                            } catch (writeErr: Throwable) {
                                if (stream != null) atomic.failWrite(stream)
                                throw writeErr
                            }
                            answer("ok")
                        } catch (e: Throwable) {
                            NativeDiagnostics.record("vault", "VAULT_BIO_SEAL_ERR", "Vault biometric seal failed", "error", e as? Exception)
                            answer("failed")
                        } finally {
                            secret?.fill(0)
                        }
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                        answer("cancelled")
                    }
                },
            )
    }

    fun unlock(
        vaultKey: String,
        title: String,
        negative: String,
        done: (Map<String, Any>) -> Unit,
    ) {
        if (vaultKey.isEmpty()) return done(mapOf("status" to "missing"))
        val file = blobFile(activity, vaultKey)
        val atomic = android.util.AtomicFile(file)
        if (!atomic.baseFile.isFile && !File("${file.path}.bak").isFile) {
            return done(mapOf("status" to "missing"))
        }
        val raw = try { atomic.readFully() } catch (_: Exception) { return done(mapOf("status" to "missing")) }
        if (raw.size != BLOB_LEN) {
            disable(activity, vaultKey)
            return done(mapOf("status" to "invalidated"))
        }
        val iv = raw.copyOfRange(0, IV_LEN)
        val ct = raw.copyOfRange(IV_LEN, raw.size)
        val cipher = try {
            val key = existingKey() ?: run {
                clearAll(activity)
                return done(mapOf("status" to "invalidated"))
            }
            Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, iv))
            }
        } catch (_: KeyPermanentlyInvalidatedException) {
            clearAll(activity)
            return done(mapOf("status" to "invalidated"))
        } catch (_: Exception) {
            return done(mapOf("status" to "unavailable"))
        }

        val hash = vaultHash(vaultKey)
        val capturedGen = lockGeneration.get()
        signal?.cancel()
        val cancel = CancellationSignal().also { signal = it }
        var answered = false
        fun answer(map: Map<String, Any>) {
            if (!answered) {
                answered = true
                if (signal === cancel) signal = null
                done(map)
            }
        }

        BiometricPrompt.Builder(activity)
            .setTitle(title)
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .setNegativeButton(negative, activity.mainExecutor) { _, _ -> answer(mapOf("status" to "cancelled")) }
            .build()
            .authenticate(
                BiometricPrompt.CryptoObject(cipher),
                cancel,
                activity.mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                        if (capturedGen != lockGeneration.get()) return answer(mapOf("status" to "cancelled"))
                        val authed = result.cryptoObject?.cipher ?: return answer(mapOf("status" to "failed"))
                        var plain: ByteArray? = null
                        try {
                            authed.updateAAD(aadFor(hash))
                            plain = authed.doFinal(ct)
                            if (plain.size != SECRET_LEN) {
                                disable(activity, vaultKey)
                                return answer(mapOf("status" to "invalidated"))
                            }
                            if (capturedGen != lockGeneration.get()) return answer(mapOf("status" to "cancelled"))
                            // Handoff directly to Rust via JNI; raw bytes never enter MethodChannel or Dart.
                            val token = RustKeys.bioStashKek(plain)
                            if (token.isNullOrEmpty()) {
                                return answer(mapOf("status" to "failed"))
                            }
                            answer(mapOf("status" to "ok", "token" to token))
                        } catch (e: Throwable) {
                            NativeDiagnostics.record("vault", "VAULT_BIO_OPEN_ERR", "Vault biometric unseal failed", "error", e as? Exception)
                            val permanent = e is KeyPermanentlyInvalidatedException ||
                                e is javax.crypto.AEADBadTagException ||
                                e is javax.crypto.BadPaddingException
                            if (permanent) {
                                disable(activity, vaultKey)
                                answer(mapOf("status" to "invalidated"))
                            } else {
                                answer(mapOf("status" to "failed"))
                            }
                        } finally {
                            plain?.fill(0)
                        }
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                        answer(mapOf("status" to "cancelled"))
                    }
                },
            )
    }

    fun cancel() {
        bumpLockGeneration()
        signal?.cancel()
        signal = null
    }
}
