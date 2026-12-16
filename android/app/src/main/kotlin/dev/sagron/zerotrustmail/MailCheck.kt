package dev.sagron.zerotrustmail

import android.Manifest
import android.app.NotificationManager
import android.app.job.JobScheduler
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * New-mail notifications and the outbox while the app is closed: about
 * every 15 minutes (Android's shortest repeat), when there is a connection,
 * Android starts the app's Dart code without a screen (`newMailCheck` in
 * lib/main.dart), and the outbox runs when a message is due (`outboxSend`).
 *
 * The core runs both (its background jobs on Android's JobScheduler, and
 * its notifications; see ChannelNotifyHost and ChannelOutboxScheduler in
 * lib/). This side keeps what is Mail's own: whether the app may notify,
 * clearing the notifications, and the channels a background run needs
 * ([attach], from MailApplication).
 */
object MailCheck {
    /** What ran the check and the outbox on WorkManager before this version. */
    private const val OLD_WORK_SERVICE = "androidx.work.impl.background.systemjob.SystemJobService"

    /**
     * The engine the core starts for a background run, before its
     * entrypoint runs: whether the app may notify, and the home screen
     * widget, which the check keeps current.
     */
    fun attach(context: Context, engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "zt_mail/notify").setMethodCallHandler { call, result ->
            when (call.method) {
                "notificationsAllowed" -> result.success(notificationsAllowed(context))
                // Scheduling is the app screen's business.
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "zt_mail/widget").setMethodCallHandler { call, result ->
            MailWidget.handle(context, call, result)
        }
    }

    /** The check is switched off: the notifications go too. */
    fun cancel(context: Context) {
        forgetOldWork(context)
        context.getSystemService(NotificationManager::class.java)?.cancelAll()
    }

    /**
     * Before this version WorkManager ran the check and the outbox.
     * WorkManager is no longer in the app, so what it left with Android
     * can't run: Android is told to forget it. Only while WorkManager is
     * gone, so nothing of a library that still uses it is touched.
     */
    fun forgetOldWork(context: Context) {
        try {
            Class.forName(OLD_WORK_SERVICE)
            return
        } catch (e: ClassNotFoundException) {
            // Gone, as expected.
        }
        val scheduler = context.getSystemService(JobScheduler::class.java) ?: return
        try {
            for (job in scheduler.allPendingJobs) {
                if (job.service?.className == OLD_WORK_SERVICE) scheduler.cancel(job.id)
            }
        } catch (e: RuntimeException) {
            // Asked again the next time the check is scheduled.
        }
    }

    fun notificationsAllowed(context: Context): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java)
            ?: return false
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        return manager.areNotificationsEnabled()
    }
}
