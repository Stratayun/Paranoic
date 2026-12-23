package io.github.stratayun.paranoic.platform

import android.content.Context
import android.content.Intent
import android.os.Environment
import android.os.storage.StorageManager
import android.provider.Settings
import android.system.Os
import android.system.OsConstants
import java.io.File

/**
 * Removable USB / SD drive helpers:
 * - Flushes OS file buffers (`fsync`) before safe removal.
 * - Opens Android's Storage settings screen for system-privileged unmount / filesystem format
 *   (`MOUNT_UNMOUNT_FILESYSTEMS` is signature|privileged on Android).
 */
object UsbDrives {
    private data class VerifiedVolume(
        val root: File,
        val volumeUuid: String,
        val devId: Long,
        val sessionId: String,
    )

    /** Returns the verified mounted removable non-primary volume together with its mount session identity. */
    private fun verifiedRemovableVolume(context: Context, rootPath: String): VerifiedVolume? {
        if (rootPath.isBlank()) return null
        val target = try {
            File(rootPath).canonicalFile
        } catch (_: Throwable) {
            return null
        }
        val manager = context.getSystemService(StorageManager::class.java) ?: return null
        for (vol in manager.storageVolumes) {
            if (vol.state != Environment.MEDIA_MOUNTED) continue
            if (vol.isPrimary || !vol.isRemovable) continue
            val dir = vol.directory ?: continue
            val canonical = try {
                dir.canonicalFile
            } catch (_: Throwable) {
                continue
            }
            if (canonical == target) {
                val devId = try {
                    Os.stat(canonical.absolutePath).st_dev
                } catch (_: Throwable) {
                    return null
                }
                val uuid = vol.uuid?.trim().orEmpty()
                val sessionId = "$uuid|$devId|${canonical.absolutePath}"
                return VerifiedVolume(canonical, uuid, devId, sessionId)
            }
        }
        return null
    }

    /** Returns verified removable volume session identity (`rootPath`, `volumeUuid`, `sessionId`), or null if unmounted. */
    fun inspectVolume(context: Context, rootPath: String): Map<String, Any>? {
        val vol = verifiedRemovableVolume(context.applicationContext, rootPath) ?: return null
        return mapOf(
            "rootPath" to vol.root.absolutePath,
            "volumeUuid" to vol.volumeUuid,
            "sessionId" to vol.sessionId,
        )
    }

    /** Flushes directory metadata / buffered writes on the target volume root via POSIX `fsync`. */
    fun syncVolume(path: String): Boolean {
        if (path.isBlank()) return false
        return try {
            val fd = Os.open(path, OsConstants.O_RDONLY, 0)
            try {
                Os.fsync(fd)
                true
            } finally {
                try { Os.close(fd) } catch (_: Throwable) { }
            }
        } catch (_: Throwable) {
            false
        }
    }

    /** Opens Android's system Storage settings screen (where Eject and Format live). */
    fun openStorageSettings(context: Context): Boolean {
        val actions = listOf(
            Settings.ACTION_INTERNAL_STORAGE_SETTINGS,
            Settings.ACTION_MEMORY_CARD_SETTINGS,
            Settings.ACTION_SETTINGS,
        )
        for (action in actions) {
            try {
                val intent = Intent(action).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
                context.startActivity(intent)
                return true
            } catch (_: Throwable) {
            }
        }
        return false
    }
}
