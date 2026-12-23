package io.github.stratayun.paranoic.platform

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import io.github.stratayun.paranoic.MainActivity
import io.github.stratayun.paranoic.R

/**
 * Actions on a long press of the app's icon. Dynamic, not static: a static shortcut always clears the task first
 * (the open screen would be lost), and the labels follow the language chosen in the app.
 * No file names or folders ever appear here: the launcher shows shortcuts without any unlock.
 */
object AppShortcuts {
    private const val PREFIX = "io.github.stratayun.paranoic.shortcut."
    const val LOCK = "lock"
    private val icons = mapOf(
        "scanner" to R.drawable.ic_shortcut_scanner,
        "note" to R.drawable.ic_shortcut_note,
        LOCK to R.drawable.ic_shortcut_lock,
    )

    private var pending: String? = null

    fun publish(context: Context, ids: List<String>, labels: List<String>) {
        val manager = context.getSystemService(ShortcutManager::class.java) ?: return
        val shortcuts = ids.zip(labels).mapIndexedNotNull { rank, (id, label) ->
            val icon = icons[id] ?: return@mapIndexedNotNull null
            ShortcutInfo.Builder(context, id)
                .setShortLabel(label)
                .setRank(rank)
                .setIcon(Icon.createWithResource(context, icon))
                .setIntent(Intent(PREFIX + id, null, context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP))
                .build()
        }
        // The launcher limits how often shortcuts change; a refusal only leaves the previous labels.
        try { manager.dynamicShortcuts = shortcuts } catch (_: RuntimeException) { }
    }

    /** The shortcut of [intent], or null. All but [LOCK] wait for the unlocked screen in [take]. */
    fun capture(intent: Intent?): String? {
        val id = intent?.action?.takeIf { it.startsWith(PREFIX) }?.removePrefix(PREFIX) ?: return null
        if (id !in icons) return null
        if (id != LOCK) pending = id
        return id
    }

    fun take(): String? = pending.also { pending = null }
}
