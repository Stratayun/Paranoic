package io.github.stratayun.paranoic.platform

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import io.github.stratayun.paranoic.MainActivity
import io.github.stratayun.paranoic.R

/**
 * What the shade says about the app: long work with its progress and «stop», or an open encrypted folder;
 * «lock» is there whenever a folder is open. No file or folder name is ever shown, and on the lock screen only
 * «Paranoic». Without the notification permission nothing is shown and the app works as before.
 */
object ShadeNotice {
    class State(
        val open: Int,
        val working: Boolean,
        /** 0..100, or -1 while unknown. */
        val progress: Int,
        val color: Int,
        val title: String,
        val text: String,
        val openTitle: String,
        val openText: String,
        val stopLabel: String,
        val lockLabel: String,
        val channelName: String,
        val channelDesc: String,
    )

    const val CHANNEL = "open_folders"
    const val FOLDER_ID = 4101
    const val WORK_ID = 4102
    const val ACTION_LOCK = "io.github.stratayun.paranoic.CLOSE_FOLDERS"
    const val ACTION_STOP = "io.github.stratayun.paranoic.STOP_WORK"

    /** Set by the screen: passes «stop» on to the work itself. */
    @Volatile
    var onStopRequested: (() -> Unit)? = null

    @Volatile
    var state: State? = null
        private set

    fun update(context: Context, next: State) {
        state = next
        show(context)
    }

    /** The core confirmed that every folder is locked. */
    fun foldersClosed(context: Context) {
        val now = state ?: return hide(context)
        update(context, State(0, now.working, now.progress, now.color, now.title, now.text, now.openTitle, now.openText,
            now.stopLabel, now.lockLabel, now.channelName, now.channelDesc))
    }

    fun hide(context: Context) {
        state = null
        manager(context)?.cancel(FOLDER_ID)
        WorkService.finish()
        manager(context)?.cancel(WORK_ID)
    }

    private fun show(context: Context) {
        val now = state ?: return
        val manager = manager(context) ?: return
        val allowed = context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        manager.createNotificationChannel(NotificationChannel(CHANNEL, now.channelName, NotificationManager.IMPORTANCE_LOW).apply {
            description = now.channelDesc
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_PRIVATE
        })
        if (now.working) {
            manager.cancel(FOLDER_ID)
            if (!WorkService.running) WorkService.start(context)
            if (allowed) manager.notify(WORK_ID, build(context, now))
        } else {
            WorkService.finish()
            manager.cancel(WORK_ID)
            if (now.open <= 0) manager.cancel(FOLDER_ID)
            else if (allowed) manager.notify(FOLDER_ID, build(context, now))
        }
    }

    fun build(context: Context, now: State): Notification {
        val hidden = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_quick_lock)
            .setContentTitle("Paranoic")
            .build()
        val openApp = PendingIntent.getActivity(context, 0,
            Intent(context, MainActivity::class.java).setAction(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_quick_lock)
            .setColor(now.color)
            .setContentTitle(if (now.working) now.title else now.openTitle)
            .setContentText(if (now.working) now.text else now.openText)
            .setCategory(if (now.working) Notification.CATEGORY_PROGRESS else Notification.CATEGORY_STATUS)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(hidden)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openApp)
        if (now.working) {
            builder.setProgress(100, now.progress.coerceIn(0, 100), now.progress < 0)
            builder.addAction(action(context, ACTION_STOP, now.stopLabel))
        }
        if (now.open > 0) builder.addAction(action(context, ACTION_LOCK, now.lockLabel))
        return builder.build()
    }

    private fun action(context: Context, name: String, label: String): Notification.Action = Notification.Action.Builder(
        Icon.createWithResource(context, R.drawable.ic_quick_lock), label,
        PendingIntent.getBroadcast(context, 0, Intent(context, ShadeActionReceiver::class.java).setAction(name),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)).build()

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)
}

/**
 * Keeps the process working while the app is hidden or the screen is off. It does nothing itself: the work belongs
 * to the core. Swiping the app away ends both; the core's journal then finishes or undoes what was interrupted.
 */
class WorkService : Service() {
    private var awake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val now = ShadeNotice.state
        // Android requires the notification first, even if the work ended before the service started.
        startForeground(ShadeNotice.WORK_ID,
            if (now != null) ShadeNotice.build(this, now)
            else Notification.Builder(this, ShadeNotice.CHANNEL).setSmallIcon(R.drawable.ic_quick_lock).setContentTitle("Paranoic").build(),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        instance = this
        if (now?.working != true) {
            end()
        } else if (awake == null) {
            awake = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "paranoic:work")
                .apply { setReferenceCounted(false); acquire(MAX_WORK_MS) }
        }
        return START_NOT_STICKY
    }

    /** Android 15 allows six hours a day; the work itself goes on while the app is on the screen. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        timedOut = true
        end()
    }

    private fun end() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        awake?.let { if (it.isHeld) it.release() }
        awake = null
        if (instance === this) instance = null
        running = false
        super.onDestroy()
    }

    companion object {
        private const val MAX_WORK_MS = 6 * 60 * 60 * 1000L
        private val main = Handler(Looper.getMainLooper())

        /** Main thread only, like everything here. */
        private var instance: WorkService? = null
        var running = false
            private set

        /** The day's allowance is spent: starting again for the same work would only fail. */
        private var timedOut = false

        fun start(context: Context) {
            if (timedOut) return
            running = try {
                context.startForegroundService(Intent(context, WorkService::class.java))
                true
            } catch (_: IllegalStateException) {
                // Not from the background: the work goes on without the service, and the next update tries again.
                false
            }
        }

        /** If the service has not started yet, it ends itself on start: the state no longer says «working». */
        fun finish() {
            timedOut = false
            main.post { if (ShadeNotice.state?.working != true) instance?.end() }
        }
    }
}

/** Not exported: only the app's own notification reaches it. */
class ShadeActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            // The notice goes away only after the core confirms the lock.
            ShadeNotice.ACTION_LOCK -> LockController.triggerLock(context, "Зашифрованные папки закрыты")
            ShadeNotice.ACTION_STOP -> ShadeNotice.onStopRequested?.invoke() ?: ShadeNotice.hide(context)
        }
    }
}
