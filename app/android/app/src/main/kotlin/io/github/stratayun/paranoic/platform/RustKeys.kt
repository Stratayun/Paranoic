package io.github.stratayun.paranoic.platform

import android.os.SystemClock
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec

/**
 * Android Keystore keys the Rust core calls through JNI (`paranoic-host-android`). Dart never sees them.
 * Slots: 0 the journal sealer, 2 the quick-unlock key (biometric, kept for the app lock and vault quick unlock).
 * Slot 1 belonged to the removed personal safe: its key is deleted on first use of this version.
 * `LOCK_HMAC` is a non-exportable StrongBox/TEE HMAC-SHA256 key mixed into the app-lock password check.
 * Formats and aliases are those of v3, so data moves over without re-sealing. Output: 12-byte IV || ciphertext+tag.
 */
object RustKeys {
    init {
        try { System.loadLibrary("paranoic_ffi") } catch (_: UnsatisfiedLinkError) { }
    }
    private const val JOURNAL = "paranoic-journal-v1"
    /** The removed personal safe's key; only ever deleted now. */
    private const val LEGACY_SAFE = "paranoic-notes-v1"
    private const val QUICK_WRAP = "paranoic-notes-quick-wrap-v1"
    private const val QUICK_GUARD = "paranoic-notes-quick-guard-v1"
    private const val LOCK_HMAC = "paranoic-lock-hmac-v1"
    /** Separate non-exportable StrongBox/TEE HMAC key for device-bound Paranoic vaults (never erased by lockErase). */
    private const val VAULT_BIND_HMAC = "paranoic-vault-bind-hmac-v1"
    /** Out-of-band Keystore marker recording that local rollback anchors were established on this device. */
    private const val ANCHOR_MARKER = "paranoic-anchor-established-v1"
    /** Temporary alias used only when probing Keystore hardware level on a brand-new install before any real key exists. */
    private const val HW_PROBE_TMP = "paranoic-hw-probe-tmp"
    private val aad = arrayOf("paranoic/journal/v1", "paranoic/notes/v1", "paranoic/notes/quick/v1").map { it.toByteArray() }

    private enum class KeyProtection {
        STRONGBOX,
        TEE,
        SOFTWARE,
        UNAVAILABLE,
        UNKNOWN,
    }

    private var generation = 0L
    private var permit: Pair<Boolean, Long>? = null
    private var probedHardwareBacked: Boolean? = null

    private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    private fun existing(alias: String) = store().getKey(alias, null) as? SecretKey

    private fun protectionOf(key: SecretKey): KeyProtection =
        try {
            val factory = SecretKeyFactory.getInstance(key.algorithm, "AndroidKeyStore")
            val info = factory.getKeySpec(key, KeyInfo::class.java) as KeyInfo
            when (info.securityLevel) {
                KeyProperties.SECURITY_LEVEL_STRONGBOX -> KeyProtection.STRONGBOX
                KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT -> KeyProtection.TEE
                KeyProperties.SECURITY_LEVEL_SOFTWARE -> KeyProtection.SOFTWARE
                else -> KeyProtection.UNKNOWN
            }
        } catch (_: Exception) {
            KeyProtection.UNKNOWN
        }

    private fun protectionOfAlias(alias: String): KeyProtection =
        try {
            val key = existing(alias) ?: return KeyProtection.UNAVAILABLE
            protectionOf(key)
        } catch (_: Exception) {
            KeyProtection.UNKNOWN
        }

    private fun protectionCode(level: KeyProtection): String = when (level) {
        KeyProtection.STRONGBOX -> "strongbox"
        KeyProtection.TEE -> "tee"
        KeyProtection.SOFTWARE -> "software"
        KeyProtection.UNAVAILABLE -> "unavailable"
        KeyProtection.UNKNOWN -> "unknown"
    }

    /**
     * Reports the actual `KeyProtection` of every individual Keystore purpose
     * separately without conflating device capability or one alias's backing with another.
     */
    fun keyProtectionsMap(): Map<String, String> = mapOf(
        "lockHmac" to protectionCode(protectionOfAlias(LOCK_HMAC)),
        "journal" to protectionCode(protectionOfAlias(JOURNAL)),
        "quickUnlock" to protectionCode(protectionOfAlias(QUICK_WRAP)),
        "vaultBiometrics" to protectionCode(protectionOfAlias("paranoic-vault-bio-wrap-v1")),
        "vaultBind" to protectionCode(protectionOfAlias(VAULT_BIND_HMAC)),
    )

    private fun isHardwareBacked(key: SecretKey): Boolean =
        when (protectionOf(key)) {
            KeyProtection.STRONGBOX, KeyProtection.TEE -> true
            KeyProtection.SOFTWARE, KeyProtection.UNAVAILABLE, KeyProtection.UNKNOWN -> false
        }

    private fun generate(alias: String, configure: KeyGenParameterSpec.Builder.() -> Unit): SecretKey =
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).setRandomizedEncryptionRequired(true).apply(configure).build())
        }.generateKey()

    @Volatile private var cachedJournalKey: SecretKey? = null

    @Synchronized private fun sealingKey(slot: Int): SecretKey = when (slot) {
        0 -> {
            forgetLegacySafeKey()
            cachedJournalKey ?: (existing(JOURNAL) ?: generate(JOURNAL) {}).also { cachedJournalKey = it }
        }
        2 -> { consume(true); existing(QUICK_WRAP) ?: error("quick key missing") }
        else -> error("no such key slot")
    }

    /** A key for opening; never created here: a missing key means the record cannot be opened. */
    @Synchronized private fun openingKey(slot: Int): SecretKey? = when (slot) {
        0 -> cachedJournalKey ?: existing(JOURNAL)?.also { cachedJournalKey = it }
        2 -> { consume(false); existing(QUICK_WRAP) }
        else -> null
    }

    @JvmStatic fun seal(slot: Int, data: ByteArray): ByteArray? = try {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, sealingKey(slot))
        cipher.updateAAD(aad[slot])
        cipher.iv + cipher.doFinal(data)
    } catch (_: Exception) {
        if (slot == 0) cachedJournalKey = null
        null
    } finally { data.fill(0) }

    @JvmStatic fun open(slot: Int, data: ByteArray): ByteArray? = try {
        if (data.size <= 12 + 16) null else {
            val key = openingKey(slot) ?: return null
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, data.copyOfRange(0, 12)))
            cipher.updateAAD(aad[slot])
            cipher.doFinal(data, 12, data.size - 12)
        }
    } catch (_: Exception) {
        if (slot == 0) cachedJournalKey = null
        null
    }

    /** 0 when the key is gone afterwards. */
    @JvmStatic @Synchronized fun erase(slot: Int): Int {
        if (slot == 0) cachedJournalKey = null
        if (slot == 2) revoke()
        val aliases = when (slot) { 0 -> listOf(JOURNAL); 1 -> listOf(LEGACY_SAFE); else -> listOf(QUICK_WRAP, QUICK_GUARD) }
        var failed = false
        for (alias in aliases) try {
            val keys = store()
            if (keys.containsAlias(alias)) keys.deleteEntry(alias)
            if (keys.containsAlias(alias)) failed = true
        } catch (_: Exception) { failed = true }
        return if (failed) 1 else 0
    }

    private var legacyChecked = false

    /** The removed personal safe left its key in Keystore: delete it once (its data is unreadable without it anyway). */
    @Synchronized private fun forgetLegacySafeKey() {
        if (legacyChecked) return
        legacyChecked = true
        erase(1)
    }

    /**
     * L1: Real KeyInfo + PackageManager hardware backing inspection (StrongBox -> TEE -> Software).
     * Reports StrongBox vendor context (Pixel Titan M / Samsung Knox Vault) only when Android
     * genuinely confirms `SECURITY_LEVEL_STRONGBOX` on the inspected key, AND includes per-purpose
     * `keyProtections` for every individual key alias.
     */
    @Suppress("DEPRECATION")
    fun hardwareSecurityInfo(context: android.content.Context? = null): Map<String, Any> {
        val deviceHasStrongBox = try {
            context?.packageManager?.hasSystemFeature(android.content.pm.PackageManager.FEATURE_STRONGBOX_KEYSTORE) == true
        } catch (_: Exception) {
            false
        }
        val biometricStrong = try {
            val bm = context?.getSystemService(android.hardware.biometrics.BiometricManager::class.java)
            bm?.canAuthenticate(android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_STRONG) ==
                android.hardware.biometrics.BiometricManager.BIOMETRIC_SUCCESS
        } catch (_: Exception) {
            false
        }
        val manufacturer = (android.os.Build.MANUFACTURER ?: "").trim()
        val model = (android.os.Build.MODEL ?: "").trim()
        val deviceModel = if (model.startsWith(manufacturer, ignoreCase = true)) model else "$manufacturer $model".trim()
        val perKey = keyProtectionsMap()

        fun inspectKey(alias: String): Triple<String, Boolean, Boolean>? {
            val key = existing(alias) ?: return null
            return when (protectionOf(key)) {
                KeyProtection.STRONGBOX -> Triple("strongbox", true, true)
                KeyProtection.TEE -> Triple("tee", false, true)
                KeyProtection.SOFTWARE -> Triple("software", false, false)
                KeyProtection.UNAVAILABLE -> null
                KeyProtection.UNKNOWN -> Triple("unknown", false, false)
            }
        }

        return try {
            // Inspect the real securityLevel of the actual key in Keystore.
            // Never inflate a TEE, software, or uncreated key to StrongBox solely from device capability.
            val inspected = inspectKey(VAULT_BIND_HMAC)
                ?: inspectKey(LOCK_HMAC)
                ?: inspectKey(JOURNAL)
                ?: inspectKey("paranoic-vault-bio-wrap-v1")
            val exists = inspected != null
            val level = inspected?.first ?: "none"
            val strongbox = inspected?.second == true
            val hardware = inspected?.third == true
            val chipVendor = if (strongbox) {
                when (manufacturer.lowercase()) {
                    "google" -> "Google Titan M · StrongBox"
                    "samsung" -> "Samsung Knox Vault · StrongBox"
                    else -> ""
                }
            } else {
                ""
            }
            val label = when (level) {
                "strongbox" -> if (chipVendor.isNotEmpty()) chipVendor else "Аппаратный чип StrongBox"
                "tee" -> if (deviceHasStrongBox) "Аппаратный TEE (ключ не в StrongBox)" else "Подтверждённый аппаратный TEE"
                "software" -> "Программный Keystore (без TEE)"
                "none" -> if (deviceHasStrongBox) "Ключ ещё не создан (доступен StrongBox)" else "Ключ приложения ещё не создан"
                else -> "Аппаратный уровень не подтверждён"
            }
            mapOf(
                "exists" to exists,
                "level" to level,
                "label" to label,
                "strongbox" to strongbox,
                "hardwareBacked" to hardware,
                "deviceSupportsStrongBox" to deviceHasStrongBox,
                "chipVendor" to chipVendor,
                "biometricStrong" to biometricStrong,
                "deviceModel" to deviceModel,
                "keyProtections" to perKey,
            )
        } catch (_: Exception) {
            mapOf(
                "exists" to false,
                "level" to "unknown",
                "label" to "Не удалось проверить Keystore",
                "strongbox" to false,
                "hardwareBacked" to false,
                "deviceSupportsStrongBox" to deviceHasStrongBox,
                "chipVendor" to "",
                "biometricStrong" to biometricStrong,
                "deviceModel" to deviceModel,
                "keyProtections" to perKey,
            )
        }
    }

    /** L1: 2 when the actual Keystore key is backed by StrongBox or confirmed TEE hardware, 1 otherwise. */
    @JvmStatic fun guarantee(@Suppress("UNUSED_PARAMETER") slot: Int): Int {
        val info = hardwareSecurityInfo()
        return if (info["hardwareBacked"] == true) 2 else 1
    }

    @JvmStatic fun established(@Suppress("UNUSED_PARAMETER") slot: Int): Int =
        try { if (store().containsAlias(JOURNAL)) 1 else 0 } catch (_: Exception) { 0 }

    @JvmStatic fun quickSupported(@Suppress("UNUSED_PARAMETER") slot: Int): Int = 1

    // ---------------------------------------------------------------- rollback-anchor trust marker

    /**
     * Out-of-band check for whether rollback anchors were previously established on this device.
     * Returns 1 if established, 0 if fresh device, -1 on Keystore error (never converted to 0).
     */
    @JvmStatic @Synchronized fun anchorEstablished(): Int = try {
        if (store().containsAlias(ANCHOR_MARKER)) 1 else 0
    } catch (_: Exception) {
        -1
    }

    /**
     * Records that rollback anchors have been established on this device by creating `ANCHOR_MARKER`
     * in Android Keystore. Returns 1 on success, -1 on failure.
     */
    @JvmStatic @Synchronized fun markAnchorEstablished(): Int = try {
        val keys = store()
        if (keys.containsAlias(ANCHOR_MARKER)) {
            1
        } else {
            val spec = KeyGenParameterSpec.Builder(ANCHOR_MARKER, KeyProperties.PURPOSE_SIGN)
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setKeySize(256)
                .build()
            KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore").apply {
                init(spec)
                generateKey()
            }
            if (keys.containsAlias(ANCHOR_MARKER)) 1 else -1
        }
    } catch (_: Exception) {
        -1
    }

    // ---------------------------------------------------------------- JNI biometric slot-KEK handoff

    @JvmStatic external fun bioTakeKek(token: String): ByteArray?
    @JvmStatic external fun bioDiscardKek(token: String)
    @JvmStatic external fun bioStashKek(secret: ByteArray): String?
    @JvmStatic external fun bioStashAppLockToken(): String?
    /** Direct Android -> Rust emergency Quick Lock returning 1 (locked), 0 (not started), or -1 (error). */
    @JvmStatic external fun emergencyLockAll(): Int

    // ---------------------------------------------------------------- hardware-bound app lock (HMAC-SHA256)

    private fun generateLockHmac(strongBox: Boolean): SecretKey =
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore").apply {
            val spec = KeyGenParameterSpec.Builder(LOCK_HMAC, KeyProperties.PURPOSE_SIGN)
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setKeySize(256)
            if (strongBox) spec.setIsStrongBoxBacked(true)
            init(spec.build())
        }.generateKey()

    /** Returns the non-exportable chip HMAC key; never creates a replacement during verification (`create == false`). */
    @Synchronized private fun lockHmacKey(create: Boolean): SecretKey? {
        existing(LOCK_HMAC)?.let { return it }
        if (!create) return null
        return try {
            generateLockHmac(strongBox = true)
        } catch (_: Exception) {
            generateLockHmac(strongBox = false)
        }
    }

    /** Deterministic 32-byte HMAC-SHA256 inside StrongBox/TEE over `data` (Argon2id digest + salt, never the raw password). */
    @JvmStatic @Synchronized fun lockMix(data: ByteArray, create: Boolean): ByteArray? = try {
        val key = lockHmacKey(create) ?: return null
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(key)
        mac.doFinal(data)
    } catch (_: Exception) { null } finally { data.fill(0) }

    /** Removes the app-lock hardware binding key; returns 0 when gone afterwards. */
    @JvmStatic @Synchronized fun lockErase(): Int = try {
        val keys = store()
        if (keys.containsAlias(LOCK_HMAC)) keys.deleteEntry(LOCK_HMAC)
        if (keys.containsAlias(LOCK_HMAC)) 1 else 0
    } catch (_: Exception) { 1 }

    // ---------------------------------------------------------------- hardware-bound vaults (separate HMAC-SHA256)

    private fun generateHmacAlias(alias: String, strongBox: Boolean): SecretKey =
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore").apply {
            val spec = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setKeySize(256)
            if (strongBox) spec.setIsStrongBoxBacked(true)
            init(spec.build())
        }.generateKey()

    @Synchronized private fun vaultBindHmacKey(create: Boolean): SecretKey? {
        existing(VAULT_BIND_HMAC)?.let { return it }
        if (!create) return null
        return try {
            generateHmacAlias(VAULT_BIND_HMAC, strongBox = true)
        } catch (_: Exception) {
            generateHmacAlias(VAULT_BIND_HMAC, strongBox = false)
        }
    }

    /**
     * Checks whether creating a *new* hardware-backed device-bound vault is supported (StrongBox or TEE).
     * Never deletes or modifies any existing real key. Returns 1 when StrongBox/TEE is confirmed, 0 otherwise.
     */
    @JvmStatic @Synchronized fun vaultBindHardwareAvailable(): Int = try {
        val existingReal = existing(VAULT_BIND_HMAC) ?: existing(LOCK_HMAC) ?: existing(JOURNAL)
        if (existingReal != null) {
            if (isHardwareBacked(existingReal)) 1 else 0
        } else {
            val cached = probedHardwareBacked
            if (cached != null) {
                if (cached) 1 else 0
            } else {
                val hw = try {
                    val probe = try {
                        generateHmacAlias(HW_PROBE_TMP, strongBox = true)
                    } catch (_: Exception) {
                        generateHmacAlias(HW_PROBE_TMP, strongBox = false)
                    }
                    isHardwareBacked(probe)
                } finally {
                    try {
                        val keys = store()
                        if (keys.containsAlias(HW_PROBE_TMP)) keys.deleteEntry(HW_PROBE_TMP)
                    } catch (_: Exception) {
                    }
                }
                probedHardwareBacked = hw
                if (hw) 1 else 0
            }
        }
    } catch (_: Exception) {
        0
    }

    /**
     * Deterministic 32-byte HMAC-SHA256 inside StrongBox/TEE for device-bound Paranoic vaults (`domain || vault_id`).
     * On creation (`create == true`), refuses software-only or unknown Keystore backing without deleting existing keys.
     * On open (`create == false`), always allows opening pre-existing vaults.
     */
    @JvmStatic @Synchronized fun vaultBindMix(data: ByteArray, create: Boolean): ByteArray? = try {
        val key = vaultBindHmacKey(create) ?: return null
        if (create && !isHardwareBacked(key)) {
            return null
        }
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(key)
        mac.doFinal(data)
    } catch (_: Exception) { null } finally { data.fill(0) }

    // ---------------------------------------------------------------- quick unlock

    internal data class Prepared(val cipher: Cipher, val generation: Long, val enabling: Boolean)

    private fun guardCipher(): Cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
        init(Cipher.ENCRYPT_MODE, existing(QUICK_GUARD) ?: error("quick key missing"))
    }

    /** Before the biometric prompt: enabling makes fresh keys; unlocking never creates replacements. */
    @Synchronized internal fun prepare(enabling: Boolean): Prepared {
        revoke()
        if (enabling) {
            check(erase(2) == 0)
            for ((alias, timeout) in listOf(QUICK_WRAP to 15, QUICK_GUARD to 0)) generate(alias) {
                setUserAuthenticationRequired(true)
                setUserAuthenticationParameters(timeout, KeyProperties.AUTH_BIOMETRIC_STRONG)
                setInvalidatedByBiometricEnrollment(true)
                setUnlockedDeviceRequired(true)
            }
        } else check(existing(QUICK_WRAP) != null)
        return Prepared(guardCipher(), generation, enabling)
    }

    /** After the prompt: grants one use within 15 seconds, for the operation it was prepared for. */
    @Synchronized internal fun authorize(prepared: Prepared, authenticated: Cipher): Boolean {
        if (prepared.generation != generation || authenticated !== prepared.cipher) return false
        return try {
            authenticated.doFinal("paranoic/notes/quick/auth".toByteArray()).fill(0)
            permit = prepared.enabling to (SystemClock.elapsedRealtime() + 15_000)
            true
        } catch (_: Exception) { permit = null; false }
    }

    @Synchronized internal fun revoke() { ++generation; permit = null }

    private fun consume(enabling: Boolean) {
        val allowed = permit
        permit = null
        check(allowed != null && allowed.first == enabling && SystemClock.elapsedRealtime() <= allowed.second)
        guardCipher() // also checks the enrollment guard is still valid
    }
}
