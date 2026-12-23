package io.github.stratayun.paranoic.platform

import android.media.MediaMetadataRetriever
import java.io.File

/** A cover for a video tile: one frame near the start, scaled to [side], as JPEG. Only for files the gallery
 * already lists; nothing is stored. */
object VideoFrames {
    fun frame(path: String, side: Int): ByteArray? {
        if (!File(path).isFile || side !in 32..1024) return null
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(path)
            val frame = retriever.getScaledFrameAtTime(1_000_000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, side, side)
            frame?.let { bitmap ->
                try { AndroidMediaBridge.compressWebp(bitmap, side) } finally { bitmap.recycle() }
            }
        } catch (_: Exception) { null } finally { try { retriever.release() } catch (_: Exception) {} }
    }
}
