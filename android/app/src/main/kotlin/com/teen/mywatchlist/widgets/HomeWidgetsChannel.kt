package com.teen.mywatchlist.widgets

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.widget.RemoteViews
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * The app's side of the home screen widgets (#501):
 * - `refresh`: draws the widgets again (the app just wrote a new snapshot);
 * - `count`: how many widgets are on the home screen;
 * - `pinAnime` (malId, title, cover file, style): asks the launcher to add an anime widget, else a
 *   plain shortcut; answers `widget`, `shortcut` or `unsupported`;
 * - `pinCalendar`: asks the launcher to add the calendar widget;
 * - `takePayload`: what a widget tap asked to open when it started the app.
 * A widget tap while the app runs calls `open` (payload) on the Dart side.
 */
class HomeWidgetsChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, NAME)
    private var pending: String? = null

    init {
        current = this
        channel.setMethodCallHandler { call, result ->
            val context = activity.applicationContext
            when (call.method) {
                "refresh" -> {
                    HomeWidgets.updateAll(context)
                    result.success(null)
                }
                "count" -> result.success(HomeWidgets.count(context))
                "pinCalendar" -> result.success(pinWidget(CalendarWidget::class.java, null))
                "pinAnime" -> {
                    val malId = call.argument<Int>("malId") ?: 0
                    val title = call.argument<String>("title") ?: ""
                    val cover = call.argument<String>("cover")
                    val style = call.argument<String>("style") ?: "card"
                    if (malId <= 0) {
                        result.error("bad_args", "malId is required", null)
                        return@setMethodCallHandler
                    }
                    result.success(pinAnime(malId, title, cover, style))
                }
                "setShortcuts" -> {
                    @Suppress("UNCHECKED_CAST")
                    val items = (call.arguments as? List<Map<String, String>>) ?: emptyList()
                    AppShortcuts.set(context, items)
                    result.success(null)
                }
                "takePayload" -> {
                    dartReady = true
                    result.success(pending)
                    pending = null
                }
                else -> result.notImplemented()
            }
        }
    }

    /** A widget was added or needs data: the running app writes a new snapshot. */
    fun askRefresh() {
        activity.runOnUiThread { channel.invokeMethod("stale", null) }
    }

    fun detach() {
        if (current === this) current = null
    }

    /** A widget tap: remembered until the app asks ([takePayload]), or sent right away. */
    fun handle(intent: Intent?, running: Boolean) {
        if (intent?.action != HomeWidgets.ACTION_OPEN) return
        val widgetId = intent.getIntExtra(HomeWidgets.EXTRA_WIDGET, AppWidgetManager.INVALID_APPWIDGET_ID)
        if (widgetId != AppWidgetManager.INVALID_APPWIDGET_ID) AnimeWidget.markSeen(activity.applicationContext, widgetId)
        val payload = intent.getStringExtra(HomeWidgets.EXTRA_PAYLOAD)?.ifEmpty { null } ?: return
        // Handled once: a recreated activity must not open it again.
        intent.action = null
        // The music player keeps the Dart side alive when the activity closes: a new activity
        // then sends the tap right away instead of waiting for a start that already happened.
        if (running || dartReady) channel.invokeMethod("open", payload) else pending = payload
    }

    private fun pinWidget(provider: Class<*>, callback: PendingIntent?, preview: RemoteViews? = null): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = AppWidgetManager.getInstance(activity)
        if (!manager.isRequestPinAppWidgetSupported) return false
        // The launcher's dialog shows [preview] (the anime's cover and name) when it can.
        val extras = preview?.let { Bundle().apply { putParcelable(AppWidgetManager.EXTRA_APPWIDGET_PREVIEW, it) } }
        return manager.requestPinAppWidget(ComponentName(activity, provider), extras, callback)
    }

    private fun pinAnime(malId: Int, title: String, cover: String?, style: String): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return "unsupported"
        val context = activity.applicationContext
        val done = Intent(context, WidgetPinReceiver::class.java).apply {
            action = WidgetPinReceiver.ACTION
            putExtra(WidgetPinReceiver.EXTRA_MAL_ID, malId)
            putExtra(WidgetPinReceiver.EXTRA_TITLE, title)
            putExtra(WidgetPinReceiver.EXTRA_COVER, cover)
            putExtra(WidgetPinReceiver.EXTRA_STYLE, style)
        }
        // Mutable: the launcher adds the new widget's id to it.
        val mutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        val callback = PendingIntent.getBroadcast(
            context, malId, done, PendingIntent.FLAG_UPDATE_CURRENT or mutable,
        )
        val preview = AnimeWidget.preview(context, title, cover, style)
        if (pinWidget(AnimeWidget::class.java, callback, preview)) return "widget"
        // The launcher takes no widgets from apps: a plain shortcut (no badge).
        val shortcuts = activity.getSystemService(ShortcutManager::class.java) ?: return "unsupported"
        if (!shortcuts.isRequestPinShortcutSupported) return "unsupported"
        val open = Intent(context, com.teen.mywatchlist.MainActivity::class.java).apply {
            action = HomeWidgets.ACTION_OPEN
            putExtra(HomeWidgets.EXTRA_PAYLOAD, "anime:$malId")
        }
        val icon = HomeWidgets.cover(cover, 192, 1f, 96f)?.let { Icon.createWithBitmap(it) }
            ?: Icon.createWithResource(context, com.teen.mywatchlist.R.mipmap.ic_launcher)
        val info = ShortcutInfo.Builder(context, "anime_$malId")
            .setShortLabel(title.ifEmpty { "MyWatchList" }.take(24))
            .setLongLabel(title.ifEmpty { "MyWatchList" })
            .setIcon(icon)
            .setIntent(open)
            .build()
        return if (shortcuts.requestPinShortcut(info, null)) "shortcut" else "unsupported"
    }

    companion object {
        const val NAME = "com.teen.mywatchlist/home_widgets"

        /** The Dart side already read its launch tap (it lives as long as the process). */
        @Volatile
        private var dartReady = false

        /** The running app's channel, if any. */
        @Volatile
        var current: HomeWidgetsChannel? = null
    }
}
