package dev.sagron.zerotrustmail

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * FlutterFragmentActivity, not FlutterActivity: the biometric prompt
 * (local_auth) needs a FragmentActivity.
 */
class MainActivity : FlutterFragmentActivity() {
    // The answer owed for Android's question about notifications.
    private var notificationsResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Read by lib/notify/notify_host.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zt_mail/notify")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> {
                        MailCheck.schedule(applicationContext)
                        result.success(null)
                    }
                    "cancel" -> {
                        MailCheck.cancel(applicationContext)
                        result.success(null)
                    }
                    "outboxAt" -> {
                        MailCheck.scheduleOutbox(
                            applicationContext,
                            call.argument<Number>("delayMs")?.toLong() ?: 0L,
                        )
                        result.success(null)
                    }
                    "outboxCancel" -> {
                        MailCheck.cancelOutbox(applicationContext)
                        result.success(null)
                    }
                    "notificationsAllowed" ->
                        result.success(MailCheck.notificationsAllowed(applicationContext))
                    "askNotifications" -> askNotifications(result)
                    else -> result.notImplemented()
                }
            }
    }

    // Android 13 and newer ask the user before an app may notify.
    private fun askNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(MailCheck.notificationsAllowed(applicationContext))
            return
        }
        if (notificationsResult != null) {
            result.error("notify", "already asking", null)
            return
        }
        notificationsResult = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), ASK_NOTIFICATIONS)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != ASK_NOTIFICATIONS) return
        val result = notificationsResult ?: return
        notificationsResult = null
        result.success(MailCheck.notificationsAllowed(applicationContext))
    }

    private companion object {
        const val ASK_NOTIFICATIONS = 7
    }
}
