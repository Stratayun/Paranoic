package io.github.stratayun.paranoic.platform

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.net.Uri
import android.provider.Settings
import android.webkit.MimeTypeMap

/**
 * Which app opens a format by default. Android lets only the owner choose it, per format, in the system's
 * own dialog («Всегда»): [choose] brings that dialog up with an empty address of our own, [isProbe] tells it
 * from a real file when the owner picks Paranoic.
 */
object DefaultApps {
    private const val PROBE = "probe"

    /** Formats some phones have no type for. */
    private val fallbackMime = mapOf(
        "fb2" to "application/x-fictionbook+xml",
        "epub" to "application/epub+zip",
        "7z" to "application/x-7z-compressed",
        "md" to "text/markdown",
        "mkv" to "video/x-matroska",
        "flac" to "audio/flac",
    )

    private fun authority(context: Context) = "${context.packageName}.openwith"

    private fun probe(context: Context, ext: String): Intent {
        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: fallbackMime[ext] ?: "application/octet-stream"
        val uri = Uri.Builder().scheme("content").authority(authority(context)).appendPath(PROBE).appendPath("sample.$ext").build()
        return Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }

    fun isProbe(context: Context, intent: Intent?): Boolean = intent?.action == Intent.ACTION_VIEW &&
        intent.data?.authority == authority(context) && intent.data?.pathSegments?.firstOrNull() == PROBE

    /** The chosen app, or null while the system asks. The asking dialog itself is not among the apps that open the file. */
    private fun owner(context: Context, intent: Intent): ResolveInfo? {
        val pm = context.packageManager
        val best = pm.resolveActivity(intent, PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong())) ?: return null
        val able = pm.queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong()))
        return best.takeIf { b -> able.any { it.activityInfo.packageName == b.activityInfo.packageName && it.activityInfo.name == b.activityInfo.name } }
    }

    /** For each format: "" while the system asks, "own" for Paranoic, otherwise the other app's name after ":". */
    fun owners(context: Context, formats: List<String>): Map<String, String> = formats.associateWith { ext ->
        val info = try { owner(context, probe(context, ext)) } catch (_: Exception) { null }
        when {
            info == null -> ""
            info.activityInfo.packageName == context.packageName -> "own"
            else -> ":" + info.loadLabel(context.packageManager)
        }
    }

    /** Shows the system's dialog; false when an app is already chosen, for then it would just open. */
    fun choose(activity: Activity, ext: String): Boolean = try {
        val intent = probe(activity, ext)
        if (owner(activity, intent) != null) false else { activity.startActivity(intent); true }
    } catch (_: Exception) {
        false
    }

    /** The system page of the app that opens [ext] now: only there its choice can be taken back. */
    fun ownerSettings(activity: Activity, ext: String) {
        try {
            val pkg = owner(activity, probe(activity, ext))?.activityInfo?.packageName ?: return
            activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", pkg, null)))
        } catch (_: Exception) {
        }
    }

    /** Gives back every format chosen for Paranoic; an app may do this only for itself. */
    @Suppress("DEPRECATION")
    fun clearOwn(context: Context) {
        try { context.packageManager.clearPackagePreferredActivities(context.packageName) } catch (_: Exception) { }
    }
}
