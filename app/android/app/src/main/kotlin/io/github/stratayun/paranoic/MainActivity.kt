package io.github.stratayun.paranoic

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.net.Uri
import android.provider.Settings
import android.view.View
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.github.stratayun.paranoic.platform.AndroidMediaBridge
import io.github.stratayun.paranoic.platform.AppShortcuts
import io.github.stratayun.paranoic.platform.DefaultApps
import io.github.stratayun.paranoic.platform.DocumentWorkers
import io.github.stratayun.paranoic.platform.IncomingShare
import io.github.stratayun.paranoic.platform.LockController
import io.github.stratayun.paranoic.platform.MediaTools
import io.github.stratayun.paranoic.platform.NativeDiagnostics
import io.github.stratayun.paranoic.platform.OcrEngine
import io.github.stratayun.paranoic.platform.OpenWithProvider
import io.github.stratayun.paranoic.platform.QuickUnlockPrompt
import io.github.stratayun.paranoic.platform.SafBridge
import io.github.stratayun.paranoic.platform.SecureClipboard
import io.github.stratayun.paranoic.platform.SmartHygieneAnalyzer
import io.github.stratayun.paranoic.platform.StorageAccess
import io.github.stratayun.paranoic.platform.ThreatProbe
import io.github.stratayun.paranoic.platform.UsbDrives
import io.github.stratayun.paranoic.platform.VaultBiometrics
import io.github.stratayun.paranoic.platform.ShadeNotice

/**
 * The Flutter host. Everything with secrets runs in Rust; Kotlin only answers system questions over the
 * "paranoic/platform" channel (no secrets cross it) and holds the Keystore keys Rust calls (RustKeys).
 */
class MainActivity : FlutterActivity() {
    private val quickPrompt by lazy { QuickUnlockPrompt(this) }
    private val vaultBiometrics by lazy { VaultBiometrics(this) }
    private var platformChannel: MethodChannel? = null
    private var overlayProtected = false
    private var accessibilityProtected = false

    companion object {
        // Loads the Rust core before Dart does, so JNI_OnLoad can hand it the Keystore keys (RustKeys).
        init { try { System.loadLibrary("paranoic_ffi") } catch (_: UnsatisfiedLinkError) { } }
        private const val NOTIFICATIONS_REQUEST = 7292
        private const val SAF_PICK_REQUEST = 7293
    }

    private var safPickResult: MethodChannel.Result? = null

    @Deprecated("FlutterActivity forwards activity results through this callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == SAF_PICK_REQUEST) {
            val result = safPickResult
            safPickResult = null
            val uri = if (resultCode == RESULT_OK) data?.data else null
            if (uri == null) {
                result?.success(null)
            } else {
                val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                var persisted = false
                try {
                    contentResolver.takePersistableUriPermission(uri, flags)
                    persisted = true
                } catch (_: SecurityException) {
                    try {
                        contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        persisted = true
                    } catch (_: Throwable) { }
                } catch (_: Throwable) { }
                if (!persisted) {
                    result?.success(null)
                } else {
                    val label = SafBridge.displayLabel(this, uri)
                    result?.success(mapOf("uri" to uri.toString(), "label" to label))
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        // Screenshots are off until the settings say otherwise: closed by default, before the first frame.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        // Nothing is open at start: a notice left by a previous run goes away.
        ShadeNotice.hide(this)
        DocumentWorkers.init(this)
        AndroidMediaBridge.init(this)
        SafBridge.init(this)
        SafBridge.recoverInterruptedWrites(this)
        IncomingShare.pruneStale(this)
        MediaTools.recoverInterruptedOperations(this)
        super.onCreate(savedInstanceState)
        applySelfDefenseWindowFlags()
        if (savedInstanceState == null) receive(intent)
    }

    /** A shared or opened file, or a shortcut of the app's icon. */
    private fun receive(intent: Intent?) {
        // The owner picked Paranoic in the «open by default» dialog: there is no file behind it.
        if (DefaultApps.isProbe(this, intent)) { setIntent(Intent(Intent.ACTION_MAIN)); return }
        val shortcut = AppShortcuts.capture(intent)
        if (shortcut == AppShortcuts.LOCK) {
            LockController.triggerLock(this, "Всё заблокировано")
            moveTaskToBack(true)
        } else if (shortcut != null) {
            platformChannel?.invokeMethod("shortcut", null)
        }
        val captured = shortcut != null || IncomingShare.capture(this, intent) {
            runOnUiThread { platformChannel?.invokeMethod("incomingShare", null) }
        }
        if (captured) setIntent(Intent(Intent.ACTION_MAIN))
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        receive(intent)
    }

    override fun onStart() {
        super.onStart()
        AndroidMediaBridge.startObserving(this) {
            platformChannel?.invokeMethod("mediaChanged", null)
        }
    }

    override fun onResume() {
        super.onResume()
        applySelfDefenseWindowFlags()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= android.content.ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) {
            SmartHygieneAnalyzer.clearCache()
        }
    }

    @Suppress("OVERRIDE_DEPRECATION")
    override fun onLowMemory() {
        super.onLowMemory()
        SmartHygieneAnalyzer.clearCache()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "paranoic/platform")
        platformChannel = channel
        LockController.onCancelPrompts = {
            quickPrompt.cancel()
            vaultBiometrics.cancel()
        }
        ShadeNotice.onStopRequested = { platformChannel?.invokeMethod("stopWork", null) }
        LockController.onLockRequested = { onDone ->
            val ch = platformChannel
            if (ch == null) {
                onDone(false)
            } else {
                ch.invokeMethod("quickLock", null, object : MethodChannel.Result {
                    override fun success(result: Any?) { onDone(result != false) }
                    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) { onDone(false) }
                    override fun notImplemented() { onDone(false) }
                })
            }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "authorizeQuick" -> quickPrompt.authorize(
                    enabling = call.argument<Boolean>("enabling") == true,
                    title = call.argument<String>("title"),
                    negative = call.argument<String>("negative"),
                ) { result.success(it) }
                "authorizeQuickUnlock" -> quickPrompt.authorizeUnlock(
                    title = call.argument<String>("title"),
                    negative = call.argument<String>("negative"),
                ) { token -> runOnUiThread { result.success(token) } }
                "copySensitive" -> {
                    val text = call.argument<String>("text") ?: ""
                    val ttlMs = (call.argument<Number>("ttlMs")?.toLong()) ?: 60_000L
                    result.success(SecureClipboard.copySensitive(this, text, ttlMs))
                }
                "clearSensitiveClipboard" -> {
                    SecureClipboard.clearIfMine(this)
                    result.success(null)
                }
                "biometricStatus" -> result.success(biometricStatus())
                "vaultBioHas" -> result.success(VaultBiometrics.hasEnrollment(this, call.argument<String>("vaultKey") ?: ""))
                "vaultBioEnable" -> vaultBiometrics.enable(
                    vaultKey = call.argument<String>("vaultKey") ?: "",
                    token = call.argument<String>("token") ?: "",
                    title = call.argument<String>("title") ?: "Enable fingerprint",
                    negative = call.argument<String>("negative") ?: "Cancel",
                ) { status -> runOnUiThread { result.success(status) } }
                "vaultBioUnlock" -> vaultBiometrics.unlock(
                    vaultKey = call.argument<String>("vaultKey") ?: "",
                    title = call.argument<String>("title") ?: "Unlock folder",
                    negative = call.argument<String>("negative") ?: "Use password",
                ) { payload -> runOnUiThread { result.success(payload) } }
                "vaultBioDisable" -> {
                    VaultBiometrics.disable(this, call.argument<String>("vaultKey") ?: "")
                    result.success(null)
                }
                "vaultBioClearAll" -> {
                    VaultBiometrics.clearAll(this)
                    result.success(null)
                }
                "shade" -> {
                    val text = { key: String -> call.argument<String>(key) ?: "" }
                    ShadeNotice.update(this, ShadeNotice.State(
                        open = call.argument<Int>("open") ?: 0,
                        working = call.argument<Boolean>("working") == true,
                        progress = call.argument<Int>("progress") ?: -1,
                        color = call.argument<Int>("color") ?: 0,
                        title = text("title"), text = text("text"),
                        openTitle = text("openTitle"), openText = text("openText"),
                        stopLabel = text("stop"), lockLabel = text("lock"),
                        channelName = text("channelName"), channelDesc = text("channelDesc"),
                    ))
                    result.success(null)
                }
                "requestNotifications" -> {
                    if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATIONS_REQUEST)
                    }
                    result.success(null)
                }
                "secureWindow" -> {
                    secureWindow(screenshots = call.argument<Boolean>("screenshots") == true,
                        recents = call.argument<Boolean>("hideInRecents") != false)
                    result.success(null)
                }
                "storageGranted" -> result.success(StorageAccess.granted(this))
                "requestStorage" -> {
                    try { startActivity(StorageAccess.settingsIntent(this)) } catch (_: Exception) { }
                    result.success(null)
                }
                // Runtime permissions the app holds are given back: they lapse when the app closes.
                // "All files access" is not a runtime permission: only the system page can take it back.
                "revokePermissions" -> {
                    val held = listOf(Manifest.permission.CAMERA).filter { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
                    if (held.isNotEmpty()) revokeSelfPermissionsOnKill(held)
                    result.success(mapOf("held" to held.size, "revoked" to true))
                }
                "appSettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
                    } catch (_: Exception) { }
                    result.success(null)
                }
                "volumes" -> result.success(if (StorageAccess.granted(this)) StorageAccess.volumes(this) else emptyList())
                "pickSafFolder" -> {
                    if (safPickResult != null) {
                        result.success(null)
                    } else try {
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                            addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
                            )
                        }
                        safPickResult = result
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, SAF_PICK_REQUEST)
                    } catch (_: Exception) {
                        safPickResult = null
                        result.success(null)
                    }
                }
                "releaseSafFolder" -> {
                    val uri = call.argument<String>("uri") ?: ""
                    if (uri.isNotEmpty()) SafBridge.releasePermission(this, uri)
                    result.success(null)
                }
                "nativeLibraryDir" -> result.success(applicationInfo.nativeLibraryDir)
                "openWith" -> result.success(OpenWithProvider.open(this, call.argument<String>("path") ?: ""))
                "shareFiles" -> result.success(OpenWithProvider.share(this, call.argument<List<String>>("paths") ?: emptyList()))
                "mediaIndex" -> AndroidMediaBridge.mediaIndexAsync(this) { list ->
                    runOnUiThread { result.success(list) }
                }
                "videoFrame" -> {
                    val path = call.argument<String>("path") ?: ""
                    val side = call.argument<Int>("side") ?: 256
                    AndroidMediaBridge.videoFrameAsync(path, side) { bytes ->
                        runOnUiThread { result.success(bytes) }
                    }
                }
                "stripPhotoMetadata" -> {
                    val path = call.argument<String>("path") ?: ""
                    MediaTools.runAsync({ MediaTools.stripPhotoMetadata(applicationContext, path) }) { name, err ->
                        runOnUiThread { if (err == null) result.success(name) else result.error("media_tool", err, null) }
                    }
                }
                "readPhotoMetadata" -> {
                    val path = call.argument<String>("path") ?: ""
                    result.success(MediaTools.readPhotoMetadata(path))
                }
                "writePhotoMetadata" -> {
                    val path = call.argument<String>("path") ?: ""
                    val author = call.argument<String>("author") ?: ""
                    val description = call.argument<String>("description") ?: ""
                    val dateTime = call.argument<String>("dateTime") ?: ""
                    val place = call.argument<String>("place") ?: ""
                    MediaTools.runAsync({ MediaTools.writePhotoMetadata(applicationContext, path, author, description, dateTime, place) }) { name, err ->
                        runOnUiThread { if (err == null) result.success(name) else result.error("media_tool", err, null) }
                    }
                }
                "editPhoto" -> {
                    val path = call.argument<String>("path") ?: ""
                    val aspect = (call.argument<Number>("aspectRatio"))?.toDouble() ?: 0.0
                    val turns = (call.argument<Number>("quarterTurns"))?.toInt() ?: 0
                    val mirror = call.argument<Boolean>("mirror") == true
                    val brightness = (call.argument<Number>("brightness"))?.toDouble() ?: 0.0
                    val maxSide = (call.argument<Number>("maxSide"))?.toInt() ?: 0
                    val quality = (call.argument<Number>("quality"))?.toInt() ?: 92
                    val stripMetadata = call.argument<Boolean>("stripMetadata") != false
                    val replaceOriginal = call.argument<Boolean>("replaceOriginal") == true
                    MediaTools.runAsync({
                        MediaTools.editPhoto(
                            applicationContext,
                            path,
                            aspect,
                            turns,
                            mirror,
                            brightness,
                            maxSide,
                            quality,
                            stripMetadata,
                            replaceOriginal,
                        )
                    }) { name, err ->
                        runOnUiThread { if (err == null) result.success(name) else result.error("media_tool", err, null) }
                    }
                }
                "trimVideo" -> {
                    val path = call.argument<String>("path") ?: ""
                    val startMs = (call.argument<Number>("startMs"))?.toLong() ?: 0L
                    val endMs = (call.argument<Number>("endMs"))?.toLong() ?: -1L
                    val suffix = call.argument<String>("suffix") ?: "фрагмент"
                    MediaTools.runAsync({ MediaTools.trimOrCleanVideo(applicationContext, path, startMs, endMs, suffix) }) { name, err ->
                        runOnUiThread { if (err == null) result.success(name) else result.error("media_tool", err, null) }
                    }
                }
                "exportAnnotatedPdf" -> {
                    val path = call.argument<String>("path") ?: ""
                    @Suppress("UNCHECKED_CAST")
                    val pages = call.argument<List<Map<String, Any?>>>("pages") ?: emptyList()
                    MediaTools.runAsync({ MediaTools.exportAnnotatedPdf(applicationContext, path, pages) }) { name, err ->
                        if (err != null) NativeDiagnostics.record("media", "PDF_EXPORT_ERR", err)
                        runOnUiThread { if (err == null) result.success(name) else result.error("media_tool", err, null) }
                    }
                }
                "ocrImage" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val languages = call.argument<String>("languages") ?: "rus+eng"
                    if (bytes == null) {
                        result.success(null)
                    } else {
                        OcrEngine.recognizeAsync(this, bytes, languages) { text ->
                            runOnUiThread { result.success(text) }
                        }
                    }
                }
                "takeIncomingShare" -> result.success(IncomingShare.takePending())
                "setShortcuts" -> {
                    AppShortcuts.publish(this, call.argument<List<String>>("ids").orEmpty(), call.argument<List<String>>("labels").orEmpty())
                    result.success(null)
                }
                "defaultOwners" -> result.success(DefaultApps.owners(this, call.argument<List<String>>("formats") ?: emptyList()))
                "defaultChoose" -> result.success(DefaultApps.choose(this, call.argument<String>("format") ?: ""))
                "defaultOwnerSettings" -> {
                    DefaultApps.ownerSettings(this, call.argument<String>("format") ?: "")
                    result.success(null)
                }
                "defaultClearOwn" -> {
                    DefaultApps.clearOwn(this)
                    result.success(null)
                }
                "takeShortcut" -> result.success(AppShortcuts.take())
                "returnToCaller" -> result.success(moveTaskToBack(true))
                "discardIncomingShare" -> {
                    @Suppress("UNCHECKED_CAST")
                    val paths = (call.argument<List<Any?>>("paths") ?: emptyList()).mapNotNull { it as? String }
                    IncomingShare.discard(this, paths)
                    result.success(null)
                }
                "deviceDiagnostics" -> result.success(NativeDiagnostics.snapshot(this))
                "clearNativeDiagnostics" -> {
                    NativeDiagnostics.clear()
                    result.success(null)
                }
                "mediaPathsRemoved" -> {
                    @Suppress("UNCHECKED_CAST")
                    val paths = (call.argument<List<Any?>>("paths") ?: emptyList()).mapNotNull { it as? String }
                    AndroidMediaBridge.notifyPathsRemoved(this, paths)
                    result.success(null)
                }
                "mediaPathsAdded" -> {
                    @Suppress("UNCHECKED_CAST")
                    val paths = (call.argument<List<Any?>>("paths") ?: emptyList()).mapNotNull { it as? String }
                    AndroidMediaBridge.notifyPathsAdded(this, paths)
                    result.success(null)
                }
                "hygieneScan" -> {
                    val rootPrefix = call.argument<String>("root") ?: ""
                    val deep = call.argument<Boolean>("deep") ?: false
                    SmartHygieneAnalyzer.scanAsync(this, rootPrefix, deep) { report ->
                        runOnUiThread { result.success(report) }
                    }
                }
                "hygieneScanCancel" -> {
                    SmartHygieneAnalyzer.cancelScan()
                    result.success(null)
                }
                "recentPhotos" -> {
                    val rootPrefix = call.argument<String>("root") ?: ""
                    val limit = call.argument<Int>("limit") ?: 4
                    AndroidMediaBridge.queryRecentPhotosAsync(this, rootPrefix, limit) { list ->
                        runOnUiThread { result.success(list) }
                    }
                }
                "securityProbe" -> result.success(ThreatProbe.run(this, overlayProtected, accessibilityProtected))
                "openAccessibilitySettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    } catch (_: Exception) { }
                    result.success(null)
                }
                "inspectRemovableDrive" -> {
                    val path = call.argument<String>("path") ?: ""
                    result.success(UsbDrives.inspectVolume(this, path))
                }
                "syncDrive" -> {
                    val path = call.argument<String>("path") ?: ""
                    SmartHygieneAnalyzer.evictRoot(path)
                    result.success(UsbDrives.syncVolume(path))
                }
                "openStorageSettings" -> result.success(UsbDrives.openStorageSettings(this))
                "revokeOpenWith" -> {
                    OpenWithProvider.revokeAll(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Self-defense (Android 14+): hide third-party overlays and mark the window
     * accessibility-data-sensitive so non-assistive services cannot read screen contents. */
    private fun applySelfDefenseWindowFlags() {
        overlayProtected = try {
            window.setHideOverlayWindows(true)
            true
        } catch (_: SecurityException) {
            false
        }
        window.decorView.setAccessibilityDataSensitive(View.ACCESSIBILITY_DATA_SENSITIVE_YES)
        window.decorView.filterTouchesWhenObscured = true
        findViewById<View>(android.R.id.content)?.let { content ->
            content.setAccessibilityDataSensitive(View.ACCESSIBILITY_DATA_SENSITIVE_YES)
            content.filterTouchesWhenObscured = true
        }
        accessibilityProtected = window.decorView.isAccessibilityDataSensitive()
    }

    /** Settings → Security: screenshots and screen recording, and the picture in recent apps. */
    /** The two settings are independent: screenshots follow «Скриншоты», the recents preview follows
     * «Скрывать в недавних». */
    private fun secureWindow(screenshots: Boolean, recents: Boolean) {
        if (screenshots) window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        else window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        setRecentsScreenshotEnabled(!recents)
    }

    private fun biometricStatus(): String {
        val manager = getSystemService(BiometricManager::class.java) ?: return "unsupported"
        return when (manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)) {
            BiometricManager.BIOMETRIC_SUCCESS -> "available"
            BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> "not_enrolled"
            BiometricManager.BIOMETRIC_ERROR_HW_UNAVAILABLE -> "temporarily_unavailable"
            else -> "unsupported"
        }
    }

    override fun onStop() {
        AndroidMediaBridge.stopObserving(this)
        quickPrompt.cancel()
        vaultBiometrics.cancel()
        super.onStop()
    }

    override fun onDestroy() {
        LockController.onLockRequested = null
        ShadeNotice.onStopRequested = null
        if (isFinishing) ShadeNotice.hide(this)
        LockController.onCancelPrompts = null
        platformChannel = null
        super.onDestroy()
    }
}
