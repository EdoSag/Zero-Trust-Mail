package dev.sagron.zerotrustmail

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * New-mail notifications: about every 15 minutes (Android's shortest
 * repeat), when there is a connection, Android starts the app's Dart code
 * without a screen (`newMailCheck` in lib/main.dart). It looks at each
 * inbox and posts one notification per account for new unread mail.
 * Whether it is on, and what the notifications say, is decided on the Dart
 * side; this side only schedules it, runs it, and posts.
 */
object MailCheck {
    private const val WORK = "zt_mail_new_mail_check"
    private const val OUTBOX_WORK = "zt_mail_outbox"
    private const val CHANNEL_ID = "new_mail"
    private const val FIRST_NOTIFICATION_ID = 5100

    fun schedule(context: Context) {
        val request = PeriodicWorkRequestBuilder<MailCheckWorker>(15, TimeUnit.MINUTES)
            .setConstraints(
                Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build(),
            )
            .setBackoffCriteria(BackoffPolicy.LINEAR, 15, TimeUnit.MINUTES)
            .build()
        // Kept as it is when already scheduled, so opening the app does not
        // push the next check back.
        WorkManager.getInstance(context)
            .enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, request)
    }

    /**
     * Runs the outbox (`outboxSend` in lib/main.dart) once, [delayMs] from
     * now, when there is a connection. Replaces the run asked for before:
     * the app asks again whenever the outbox changes.
     */
    fun scheduleOutbox(context: Context, delayMs: Long) {
        val request = OneTimeWorkRequestBuilder<OutboxWorker>()
            .setInitialDelay(delayMs.coerceAtLeast(0), TimeUnit.MILLISECONDS)
            .setConstraints(
                Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build(),
            )
            .setBackoffCriteria(BackoffPolicy.LINEAR, 1, TimeUnit.MINUTES)
            .build()
        WorkManager.getInstance(context)
            .enqueueUniqueWork(OUTBOX_WORK, ExistingWorkPolicy.REPLACE, request)
    }

    fun cancelOutbox(context: Context) {
        WorkManager.getInstance(context).cancelUniqueWork(OUTBOX_WORK)
    }

    fun cancel(context: Context) {
        WorkManager.getInstance(context).cancelUniqueWork(WORK)
        context.getSystemService(NotificationManager::class.java)?.cancelAll()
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

    /** One notification per account ([slot]), replaced by the next. */
    fun notify(context: Context, slot: Int, channelName: String, title: String, text: String): Boolean {
        if (!notificationsAllowed(context)) return false
        val manager = context.getSystemService(NotificationManager::class.java) ?: return false
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, channelName, NotificationManager.IMPORTANCE_DEFAULT),
        )
        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notification = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(open)
            .setAutoCancel(true)
            // Who wrote and about what stays off a locked screen.
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .build()
        manager.notify(FIRST_NOTIFICATION_ID + slot, notification)
        return true
    }
}

/** Runs the Dart side of the check in an engine of its own. */
class MailCheckWorker(context: Context, params: WorkerParameters) :
    DartJobWorker(context, params, "newMailCheck")

/** Sends the outbox while the app is closed. */
class OutboxWorker(context: Context, params: WorkerParameters) :
    DartJobWorker(context, params, "outboxSend")

/** Runs [entrypoint] of lib/main.dart in an engine of its own. */
abstract class DartJobWorker(
    context: Context,
    params: WorkerParameters,
    private val entrypoint: String,
) : CoroutineWorker(context, params) {

    override suspend fun doWork(): Result {
        val context = applicationContext
        val finished = CompletableDeferred<Unit>()
        val engine = withContext(Dispatchers.Main) {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context)
            loader.ensureInitializationComplete(context, null)
            FlutterEngine(context).also { engine ->
                MethodChannel(engine.dartExecutor.binaryMessenger, "zt_mail/notify")
                    .setMethodCallHandler { call, result ->
                        when (call.method) {
                            "notify" -> result.success(
                                MailCheck.notify(
                                    context,
                                    call.argument<Int>("slot") ?: 0,
                                    call.argument<String>("channel") ?: "",
                                    call.argument<String>("title") ?: "",
                                    call.argument<String>("text") ?: "",
                                ),
                            )
                            "notificationsAllowed" ->
                                result.success(MailCheck.notificationsAllowed(context))
                            // The outbox asks for its next run as it ends.
                            "outboxAt" -> {
                                MailCheck.scheduleOutbox(
                                    context,
                                    call.argument<Number>("delayMs")?.toLong() ?: 0L,
                                )
                                result.success(null)
                            }
                            "outboxCancel" -> {
                                MailCheck.cancelOutbox(context)
                                result.success(null)
                            }
                            "finish" -> {
                                result.success(null)
                                finished.complete(Unit)
                            }
                            // The new-mail schedule is the app screen's business.
                            else -> result.notImplemented()
                        }
                    }
                // The background check keeps the home screen widget current.
                MethodChannel(engine.dartExecutor.binaryMessenger, "zt_mail/widget")
                    .setMethodCallHandler { call, result ->
                        MailWidget.handle(context, call, result)
                    }
                engine.dartExecutor.executeDartEntrypoint(
                    DartExecutor.DartEntrypoint(loader.findAppBundlePath(), entrypoint),
                )
            }
        }
        try {
            // Slow servers get a few minutes; Android gives a job ten.
            withTimeoutOrNull(TimeUnit.MINUTES.toMillis(5)) { finished.await() }
        } finally {
            withContext(Dispatchers.Main) { engine.destroy() }
        }
        return Result.success()
    }
}
