package io.github.stratayun.paranoic.platform

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.Debug
import android.view.accessibility.AccessibilityManager
import java.io.File
import java.security.MessageDigest

/**
 * L2 baseline threat & self-defense signals (local-only, zero extra permissions, <10 ms):
 * - APK signing certificate SHA-256 verification
 * - Debugger / TracerPid detection
 * - Runtime hook heuristics in /proc/self/maps (Frida / Xposed / LSPosed / Substrate)
 * - Root environment heuristics (test-keys / su binaries / Magisk)
 * - Active third-party suspicious accessibility services
 * - Window self-defense status (setHideOverlayWindows + setAccessibilityDataSensitive)
 * - Combined with L1 KeyInfo hardware security level from [RustKeys].
 */
object ThreatProbe {
    private const val OFFICIAL_RELEASE_SHA256 =
        "B8:0C:B7:32:D9:F9:2D:0F:74:71:FA:0F:84:FC:51:E7:80:9F:84:4D:EC:C6:BB:60:DC:90:E8:10:90:5F:4A:87"

    private val suPaths = arrayOf(
        "/system/bin/su",
        "/system/xbin/su",
        "/sbin/su",
        "/su/bin/su",
        "/data/local/bin/su",
        "/data/local/xbin/su",
        "/data/adb/magisk",
    )

    private val hookTokens = arrayOf("frida", "xposed", "lsposed", "substrate", "edxposed")

    fun run(
        context: Context,
        overlayProtected: Boolean = false,
        accessibilityProtected: Boolean = false,
    ): Map<String, Any> {
        val signals = ArrayList<String>()
        val sig = apkSignatureSha256(context)
        val sigOfficial = sig.equals(OFFICIAL_RELEASE_SHA256, ignoreCase = true)
        val debugger = Debug.isDebuggerConnected() || Debug.waitingForDebugger() || tracerPid() > 0
        val hooks = detectHooks()
        val rooted = detectRoot()
        val suspiciousA11y = detectSuspiciousAccessibility(context)

        if (debugger) signals.add("debugger")
        if (hooks) signals.add("hooks")
        if (rooted) signals.add("root")
        if (suspiciousA11y.isNotEmpty()) signals.add("suspicious_accessibility")
        if (sig.isNotEmpty() && !sigOfficial) signals.add("unofficial_signature")

        val hw = RustKeys.hardwareSecurityInfo(context)
        val level = when {
            debugger || hooks -> "alert"
            rooted || suspiciousA11y.isNotEmpty() || hw["level"] == "software" -> "warn"
            else -> "clean"
        }

        return mapOf(
            "level" to level,
            "apkSignature" to sig,
            "signatureOfficial" to sigOfficial,
            "debugger" to debugger,
            "hooks" to hooks,
            "rooted" to rooted,
            "overlayProtected" to overlayProtected,
            "accessibilityProtected" to accessibilityProtected,
            "suspiciousAccessibility" to suspiciousA11y,
            "signals" to signals,
            "hardwareKey" to hw,
        )
    }

    /**
     * Inspects enabled Android accessibility services and returns third-party services that pose a
     * screen-reading, keylogging, screenshot, or gesture-injection risk.
     *
     * System/preinstalled accessibility tools (e.g. TalkBack, OEM assistive tools) are not flagged
     * so legitimate accessibility users are never pestered.
     */
    private fun detectSuspiciousAccessibility(context: Context): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        try {
            val am = context.getSystemService(AccessibilityManager::class.java) ?: return out
            val pm = context.packageManager
            val enabled = am.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK)
            val seen = HashSet<String>()
            for (info in enabled) {
                val svc = info.resolveInfo?.serviceInfo ?: continue
                val pkg = svc.packageName ?: continue
                if (pkg == context.packageName) continue
                val appInfo = svc.applicationInfo
                val flags = appInfo?.flags ?: 0
                val isSystem = (flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)) != 0
                if (isSystem) continue

                val caps = info.capabilities
                val canReadScreen = (caps and AccessibilityServiceInfo.CAPABILITY_CAN_RETRIEVE_WINDOW_CONTENT) != 0
                val canTakeScreenshot = (caps and AccessibilityServiceInfo.CAPABILITY_CAN_TAKE_SCREENSHOT) != 0
                val canKeyEvents = (caps and AccessibilityServiceInfo.CAPABILITY_CAN_REQUEST_FILTER_KEY_EVENTS) != 0
                val canGestures = (caps and AccessibilityServiceInfo.CAPABILITY_CAN_PERFORM_GESTURES) != 0
                val declaredTool = info.isAccessibilityTool

                val suspicious = (!declaredTool && (canReadScreen || canTakeScreenshot || canKeyEvents || canGestures)) ||
                    canTakeScreenshot || canKeyEvents
                if (!suspicious) continue
                if (!seen.add(pkg)) continue

                val label = try {
                    if (appInfo != null) pm.getApplicationLabel(appInfo).toString().ifBlank { pkg } else pkg
                } catch (_: Exception) {
                    pkg
                }
                out.add(
                    mapOf(
                        "label" to label,
                        "packageName" to pkg,
                        "canReadScreen" to canReadScreen,
                        "canTakeScreenshot" to canTakeScreenshot,
                        "canKeyEvents" to canKeyEvents,
                        "canGestures" to canGestures,
                        "declaredTool" to declaredTool,
                    ),
                )
            }
        } catch (_: Exception) {
        }
        return out
    }

    @Suppress("DEPRECATION")
    private fun apkSignatureSha256(context: Context): String {
        return try {
            val pm = context.packageManager
            val info = pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
            val rawBytes = info.signingInfo?.apkContentsSigners?.firstOrNull()?.toByteArray() ?: return ""
            val digest = MessageDigest.getInstance("SHA-256").digest(rawBytes)
            digest.joinToString(":") { "%02X".format(it) }
        } catch (_: Exception) {
            ""
        }
    }

    private fun tracerPid(): Int {
        return try {
            File("/proc/self/status").useLines { lines ->
                val line = lines.firstOrNull { it.startsWith("TracerPid:") } ?: return 0
                line.substringAfter(":").trim().toIntOrNull() ?: 0
            }
        } catch (_: Exception) {
            0
        }
    }

    private fun detectHooks(): Boolean {
        return try {
            File("/proc/self/maps").useLines { lines ->
                lines.any { line ->
                    val lower = line.lowercase()
                    hookTokens.any { token -> lower.contains(token) }
                }
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun detectRoot(): Boolean {
        if (Build.TAGS?.contains("test-keys") == true) return true
        return suPaths.any { path ->
            try {
                File(path).exists()
            } catch (_: Exception) {
                false
            }
        }
    }
}
