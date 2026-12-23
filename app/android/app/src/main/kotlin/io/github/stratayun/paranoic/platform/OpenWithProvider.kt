package io.github.stratayun.paranoic.platform

import android.content.ClipData
import android.content.ComponentName
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import io.github.stratayun.paranoic.MainActivity
import java.io.File
import java.security.SecureRandom
import java.util.concurrent.ConcurrentHashMap

/**
 * «Открыть с помощью»: hands one file the owner chose to another app, read-only, under an unguessable
 * token. Not exported; the receiving app gets a one-off read grant through the intent.
 * «Поделиться» sends files the same way through the system share sheet.
 *
 * Rules:
 * - Bounded TTL (15 minutes monotonic) and max active grants with automatic pruning.
 * - Minimizes filename disclosure in the content URI (`shared.<ext>` instead of original filename).
 *   A file the owner shares is announced under its own name: that is what the recipient should get.
 * - Central `revokeAll(context)` revokes URI permissions and clears grants immediately on lock.
 */
class OpenWithProvider : ContentProvider() {
    private data class Grant(
        val file: File,
        val uri: Uri,
        val displayName: String,
        val createdElapsedMs: Long,
    )

    companion object {
        private const val TTL_MS = 15L * 60_000L
        private const val MAX_ACTIVE = 100
        private val grants = ConcurrentHashMap<String, Grant>()
        private val random = SecureRandom()

        private fun authority(context: Context) = "${context.packageName}.openwith"

        private fun safeDisplayName(originalName: String): String {
            val ext = originalName.substringAfterLast('.', "").lowercase()
                .filter { it.isLetterOrDigit() }
                .take(12)
            return if (ext.isNotEmpty()) "shared.$ext" else "shared.bin"
        }

        private fun pruneExpired(context: Context? = null) {
            val now = SystemClock.elapsedRealtime()
            val expired = grants.entries.filter { now - it.value.createdElapsedMs > TTL_MS }
            for ((token, grant) in expired) {
                if (grants.remove(token, grant)) {
                    try {
                        context?.revokeUriPermission(grant.uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    } catch (_: Exception) {
                    }
                }
            }
        }

        private fun enforceCap(context: Context, adding: Int) {
            while (grants.size > MAX_ACTIVE - adding) {
                val oldest = grants.entries.minByOrNull { it.value.createdElapsedMs } ?: break
                if (grants.remove(oldest.key, oldest.value)) {
                    try {
                        context.revokeUriPermission(oldest.value.uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    } catch (_: Exception) {
                    }
                }
            }
        }

        /** Shows the system chooser for [path]; false if the file is gone or nothing can open it. */
        fun open(context: Context, path: String): Boolean {
            val file = File(path)
            if (!file.isFile) return false
            pruneExpired(context)
            enforceCap(context, 1)
            val (token, grant) = grant(context, file, safeDisplayName(file.name))
            val view = Intent(Intent.ACTION_VIEW)
                .setDataAndType(grant.uri, mime(file.name))
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            val chooser = Intent.createChooser(view, null)
                .putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(ComponentName(context, MainActivity::class.java)))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            return try {
                context.startActivity(chooser)
                true
            } catch (_: Exception) {
                grants.remove(token, grant)
                false
            }
        }

        /** Shows the system share sheet for [paths]; false if a file is gone, there are too many, or nothing takes them. */
        fun share(context: Context, paths: List<String>): Boolean {
            val files = paths.map(::File)
            if (files.isEmpty() || files.size > MAX_ACTIVE || files.any { !it.isFile }) return false
            pruneExpired(context)
            enforceCap(context, files.size)
            val issued = files.map { grant(context, it, it.name) }
            val uris = ArrayList(issued.map { it.second.uri })
            val types = files.map { mime(it.name) }.distinct()
            val type = types.singleOrNull()
                ?: types.map { it.substringBefore('/') }.distinct().singleOrNull()?.let { "$it/*" }
                ?: "*/*"
            val send = if (uris.size == 1) {
                Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
            } else {
                Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            }
            send.setType(type).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            // The read grant travels with the clip data; extras alone carry none.
            send.clipData = ClipData(null, arrayOf(type), ClipData.Item(uris[0])).apply {
                uris.drop(1).forEach { addItem(ClipData.Item(it)) }
            }
            val chooser = Intent.createChooser(send, null)
                .putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(ComponentName(context, MainActivity::class.java)))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            return try {
                context.startActivity(chooser)
                true
            } catch (_: Exception) {
                issued.forEach { (token, grant) -> grants.remove(token, grant) }
                false
            }
        }

        private fun grant(context: Context, file: File, displayName: String): Pair<String, Grant> {
            val token = ByteArray(16).also { random.nextBytes(it) }.joinToString("") { "%02x".format(it) }
            val uri = Uri.Builder()
                .scheme("content")
                .authority(authority(context))
                .appendPath(token)
                .appendPath(safeDisplayName(file.name))
                .build()
            val grant = Grant(
                file = file,
                uri = uri,
                displayName = displayName,
                createdElapsedMs = SystemClock.elapsedRealtime(),
            )
            grants[token] = grant
            return token to grant
        }

        /** Revokes every active read grant and clears the internal table (called on Quick Lock / App Lock). */
        fun revokeAll(context: Context?) {
            val snapshot = grants.entries.toList()
            grants.clear()
            if (context == null) return
            for ((_, grant) in snapshot) {
                try {
                    context.revokeUriPermission(grant.uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                } catch (_: Exception) {
                }
            }
        }

        private fun mime(name: String): String =
            MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())
                ?: "application/octet-stream"
    }

    private fun resolveGrant(uri: Uri): Grant? {
        pruneExpired(context)
        val token = uri.pathSegments.firstOrNull() ?: return null
        val grant = grants[token] ?: return null
        if (!grant.file.isFile) {
            grants.remove(token, grant)
            return null
        }
        return grant
    }

    override fun onCreate(): Boolean = true
    override fun getType(uri: Uri): String? = resolveGrant(uri)?.let { mime(it.file.name) }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor? {
        if (mode != "r") throw SecurityException("read-only")
        val grant = resolveGrant(uri) ?: return null
        return ParcelFileDescriptor.open(grant.file, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? {
        val grant = resolveGrant(uri) ?: return null
        val columns = projection ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        return MatrixCursor(columns, 1).apply {
            addRow(columns.map {
                when (it) {
                    OpenableColumns.DISPLAY_NAME -> grant.displayName
                    OpenableColumns.SIZE -> grant.file.length()
                    else -> null
                }
            })
        }
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = 0
}
