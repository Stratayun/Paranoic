package io.github.stratayun.paranoic.platform

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.os.storage.StorageManager
import android.provider.Settings

/**
 * Direct access to shared storage through "All files access".
 * Mounted volumes (internal memory, SD cards, USB drives) become places in the Rust core.
 */
object StorageAccess {
    @Suppress("UNUSED_PARAMETER")
    fun granted(context: Context): Boolean = Environment.isExternalStorageManager()

    fun settingsIntent(context: Context): Intent =
        Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:${context.packageName}"))

    /** path, label, removable — internal memory first. */
    fun volumes(context: Context): List<Map<String, Any>> {
        val manager = context.getSystemService(StorageManager::class.java)
        val found = manager.storageVolumes.filter { it.state == Environment.MEDIA_MOUNTED }.mapNotNull { volume ->
            val directory = volume.directory ?: return@mapNotNull null
            Triple(directory.absolutePath, label(volume.isPrimary, volume.isRemovable, volume.getDescription(context)), volume.isRemovable)
        }
        return found.distinctBy { it.first }.sortedBy { it.third }
            .map { mapOf("path" to it.first, "label" to it.second, "removable" to it.third) }
    }

    private fun label(primary: Boolean, removable: Boolean, description: String?): String = when {
        primary -> "Внутренняя память"
        description.isNullOrBlank() -> if (removable) "Съёмный носитель" else "Накопитель"
        else -> description
    }
}
