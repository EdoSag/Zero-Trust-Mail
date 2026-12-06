package dev.sagron.zerotrustmail

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.text.format.DateFormat
import android.text.format.DateUtils
import android.view.View
import android.widget.RemoteViews
import androidx.core.widget.RemoteViewsCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * The home screen widget: how much unread mail the inboxes hold, the
 * newest unread (only when "Show details on the home screen" is on in
 * Settings), and a button that starts a new message.
 *
 * The Dart side (lib/widget/home_widget.dart) sends each account's inbox
 * over the `zt_mail/widget` channel, from the app and from the background
 * check; it is kept here, unencrypted, because the launcher draws the
 * widget while the app's vault is locked. Without details it is only a
 * number per account.
 */
object MailWidget {
    private const val PREFS = "zt_mail_widget"
    private const val ACCOUNT = "a:"

    // What MainActivity is opened with from the widget.
    const val ACTION_COMPOSE = "dev.sagron.zerotrustmail.COMPOSE"
    const val ACTION_INBOX = "dev.sagron.zerotrustmail.INBOX"
    const val EXTRA_ACCOUNT = "account"

    // Below this height (dp) the widget shows only its header.
    private const val LIST_MIN_HEIGHT = 110

    /** The `zt_mail/widget` channel, in the app and in background jobs. */
    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "show" -> {
                val account = call.argument<String>("account")
                if (account.isNullOrEmpty()) {
                    result.success(null)
                    return
                }
                val rows = JSONArray()
                for (row in call.argument<List<Map<String, Any?>>>("rows") ?: emptyList()) {
                    rows.put(
                        JSONObject()
                            .put("from", row["from"] as? String ?: "")
                            .put("subject", row["subject"] as? String ?: "")
                            .put("at", (row["at"] as? Number)?.toLong() ?: 0L),
                    )
                }
                val entry = JSONObject()
                    .put("unread", call.argument<Int>("unread") ?: 0)
                    .put("more", call.argument<Boolean>("more") ?: false)
                    .put("rows", rows)
                prefs(context).edit().putString(ACCOUNT + account, entry.toString()).apply()
                updateAll(context)
                result.success(null)
            }
            "keepOnly" -> {
                val keep = (call.argument<List<String>>("accounts") ?: emptyList())
                    .map { ACCOUNT + it }
                    .toSet()
                val prefs = prefs(context)
                val gone = prefs.all.keys.filter { it.startsWith(ACCOUNT) && it !in keep }
                if (gone.isNotEmpty()) {
                    prefs.edit().apply { gone.forEach { remove(it) } }.apply()
                    updateAll(context)
                }
                result.success(null)
            }
            "clear" -> {
                prefs(context).edit().clear().apply()
                updateAll(context)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private class Row(val account: String, val from: String, val subject: String, val at: Long)

    private class Summary(val unread: Int, val more: Boolean, val rows: List<Row>)

    /** Every account's inbox together, newest first. */
    private fun summary(context: Context): Summary {
        var unread = 0
        var more = false
        val rows = mutableListOf<Row>()
        for ((key, value) in prefs(context).all) {
            if (!key.startsWith(ACCOUNT) || value !is String) continue
            try {
                val entry = JSONObject(value)
                unread += entry.optInt("unread")
                more = more || entry.optBoolean("more")
                val list = entry.optJSONArray("rows") ?: continue
                for (i in 0 until list.length()) {
                    val row = list.optJSONObject(i) ?: continue
                    rows.add(
                        Row(
                            key.removePrefix(ACCOUNT),
                            row.optString("from"),
                            row.optString("subject"),
                            row.optLong("at"),
                        ),
                    )
                }
            } catch (e: Exception) {
                // A broken entry is skipped; the next look rewrites it.
            }
        }
        rows.sortByDescending { it.at }
        return Summary(unread, more, rows.take(MAX_ROWS))
    }

    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, MailWidgetProvider::class.java))
        for (id in ids) update(context, manager, id)
    }

    fun update(context: Context, manager: AppWidgetManager, id: Int) {
        val summary = summary(context)
        val height = manager.getAppWidgetOptions(id)
            .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, LIST_MIN_HEIGHT)
        val views = RemoteViews(context.packageName, R.layout.mail_widget)
        val count = if (summary.more) "${summary.unread}+" else "${summary.unread}"
        views.setTextViewText(
            R.id.mail_widget_count,
            if (summary.unread == 0) {
                context.getString(R.string.mail_widget_none)
            } else {
                context.getString(R.string.mail_widget_unread, count)
            },
        )
        views.setOnClickPendingIntent(R.id.mail_widget_header, open(context, ACTION_INBOX, 0))
        views.setOnClickPendingIntent(R.id.mail_widget_compose, open(context, ACTION_COMPOSE, 1))

        val showList = height >= LIST_MIN_HEIGHT
        // Unread mail but no rows: details are off, so who wrote stays inside the app.
        val hidden = summary.unread > 0 && summary.rows.isEmpty()
        views.setViewVisibility(R.id.mail_widget_list, if (showList && !hidden) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.mail_widget_empty, if (showList && summary.rows.isEmpty() && !hidden) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.mail_widget_hidden, if (showList && hidden) View.VISIBLE else View.GONE)
        views.setOnClickPendingIntent(R.id.mail_widget_hidden, open(context, ACTION_INBOX, 0))

        if (showList && !hidden) {
            val items = RemoteViewsCompat.RemoteCollectionItems.Builder()
                .setHasStableIds(false)
                .setViewTypeCount(1)
            for ((i, row) in summary.rows.withIndex()) {
                val line = RemoteViews(context.packageName, R.layout.mail_widget_row)
                line.setTextViewText(R.id.mail_widget_row_from, row.from)
                line.setTextViewText(R.id.mail_widget_row_subject, row.subject)
                line.setTextViewText(R.id.mail_widget_row_time, time(context, row.at))
                // A tap shows that account's inbox.
                line.setOnClickFillInIntent(
                    R.id.mail_widget_row,
                    Intent().putExtra(EXTRA_ACCOUNT, row.account),
                )
                items.addItem(i.toLong(), line)
            }
            RemoteViewsCompat.setRemoteAdapter(
                context,
                views,
                id,
                R.id.mail_widget_list,
                items.build(),
            )
            views.setPendingIntentTemplate(R.id.mail_widget_list, open(context, ACTION_INBOX, 2, mutable = true))
        }
        manager.updateAppWidget(id, views)
    }

    private fun time(context: Context, at: Long): String {
        if (at <= 0L) return ""
        return if (DateUtils.isToday(at)) {
            DateFormat.getTimeFormat(context).format(at)
        } else {
            DateUtils.formatDateTime(
                context,
                at,
                DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_ABBREV_MONTH or DateUtils.FORMAT_NO_YEAR,
            )
        }
    }

    /** Opens the app (explicitly, never another app) for [action]. */
    private fun open(context: Context, action: String, code: Int, mutable: Boolean = false): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .setAction(action)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        // The list's template is filled in per row, so it must be mutable;
        // its target is fixed above, so a fill-in can't send it elsewhere.
        val flags = if (mutable) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        }
        return PendingIntent.getActivity(context, code, intent, flags)
    }

    private const val MAX_ROWS = 8
}

/** Draws [MailWidget] when Android asks (placed, resized, restarted). */
class MailWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) MailWidget.update(context, manager, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) {
        MailWidget.update(context, manager, id)
    }
}
