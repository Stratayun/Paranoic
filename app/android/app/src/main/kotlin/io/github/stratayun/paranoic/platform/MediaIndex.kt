package io.github.stratayun.paranoic.platform

import android.content.Context
import android.provider.MediaStore

/** The system's media index, for an instant first gallery: photos, videos and audio with path, size, date and length.
 * Read-only; the core's own walk stays the complete answer (folders the index skips, «.nomedia»). */
object MediaIndex {
    private const val LIMIT = 5000

    @Suppress("DEPRECATION")
    fun query(context: Context): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        val uri = MediaStore.Files.getContentUri("external")
        val columns = arrayOf(MediaStore.Files.FileColumns.DATA, MediaStore.Files.FileColumns.SIZE, MediaStore.Files.FileColumns.DATE_MODIFIED,
            MediaStore.Video.VideoColumns.DURATION)
        val selection = "${MediaStore.Files.FileColumns.MEDIA_TYPE} IN (?, ?, ?)"
        val args = arrayOf(MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE.toString(), MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toString(),
            MediaStore.Files.FileColumns.MEDIA_TYPE_AUDIO.toString())
        try {
            context.contentResolver.query(uri, columns, selection, args, "${MediaStore.Files.FileColumns.DATE_MODIFIED} DESC")?.use { c ->
                while (c.moveToNext() && out.size < LIMIT) {
                    val path = c.getString(0) ?: continue
                    out.add(mapOf("path" to path, "size" to c.getLong(1), "modified" to c.getLong(2) * 1000,
                        "duration" to (if (c.isNull(3)) 0L else c.getLong(3))))
                }
            }
        } catch (_: Exception) {}
        return out
    }
}
