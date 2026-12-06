package dev.sagron.zerotrustmail

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.ContactsContract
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

    // The answer owed for Android's question about contacts.
    private var contactsResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        suiteChannel(flutterEngine)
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

    // Read by lib/suite/suite_host.dart: hand-overs to the other
    // Zero-Trust apps, and addresses from ZT Contacts.
    private fun suiteChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zt_mail/suite")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "shareText" -> result.success(
                        shareText(
                            call.argument<String>("package") ?: "",
                            call.argument<String>("subject") ?: "",
                            call.argument<String>("text") ?: "",
                        ),
                    )
                    "contactsAllowed" -> result.success(contactsAllowed())
                    "askContacts" -> askContacts(result)
                    "findContacts" -> {
                        val query = call.argument<String>("query") ?: ""
                        val limit = call.argument<Int>("limit") ?: 8
                        // Off the main thread: the contacts database can be slow.
                        Thread {
                            val found = try {
                                findContacts(query, limit)
                            } catch (e: Exception) {
                                emptyList()
                            }
                            runOnUiThread { result.success(found) }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Hands text to one app (ZT Tasks), as Android's Share does. */
    private fun shareText(target: String, subject: String, text: String): Boolean {
        if (!target.startsWith("dev.sagron.zerotrust")) return false
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            setPackage(target)
            putExtra(Intent.EXTRA_SUBJECT, subject)
            putExtra(Intent.EXTRA_TEXT, text)
        }
        return try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    private fun contactsAllowed(): Boolean =
        checkSelfPermission(Manifest.permission.READ_CONTACTS) ==
            PackageManager.PERMISSION_GRANTED

    private fun askContacts(result: MethodChannel.Result) {
        if (contactsAllowed()) {
            result.success(true)
            return
        }
        if (contactsResult != null) {
            result.error("contacts", "already asking", null)
            return
        }
        contactsResult = result
        requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), ASK_CONTACTS)
    }

    /**
     * Addresses whose name or address contains [query], only from the
     * contacts ZT Contacts copies to the phone (its own account), never
     * from Google or other accounts.
     */
    private fun findContacts(query: String, limit: Int): List<Map<String, String>> {
        if (!contactsAllowed() || query.isBlank()) return emptyList()
        val email = ContactsContract.CommonDataKinds.Email.ADDRESS
        val name = ContactsContract.Contacts.DISPLAY_NAME_PRIMARY
        val like = "%" + query.replace("!", "!!").replace("%", "!%").replace("_", "!_") + "%"
        val found = mutableListOf<Map<String, String>>()
        contentResolver.query(
            ContactsContract.CommonDataKinds.Email.CONTENT_URI,
            arrayOf(email, name),
            "${ContactsContract.RawContacts.ACCOUNT_TYPE} = ? AND " +
                "($email LIKE ? ESCAPE '!' OR $name LIKE ? ESCAPE '!')",
            arrayOf(ZT_CONTACTS_ACCOUNT, like, like),
            "$name ASC",
        )?.use { cursor ->
            while (cursor.moveToNext() && found.size < limit) {
                val address = cursor.getString(0) ?: continue
                found.add(mapOf("email" to address, "name" to (cursor.getString(1) ?: "")))
            }
        }
        return found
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
        if (requestCode == ASK_CONTACTS) {
            val result = contactsResult ?: return
            contactsResult = null
            result.success(contactsAllowed())
            return
        }
        if (requestCode != ASK_NOTIFICATIONS) return
        val result = notificationsResult ?: return
        notificationsResult = null
        result.success(MailCheck.notificationsAllowed(applicationContext))
    }

    private companion object {
        const val ASK_NOTIFICATIONS = 7
        const val ASK_CONTACTS = 8

        // The account ZT Contacts writes its phone copy under.
        const val ZT_CONTACTS_ACCOUNT = "dev.sagron.zerotrustcontacts.account"
    }
}
