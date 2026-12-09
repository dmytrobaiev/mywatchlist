package com.teen.mywatchlist.widgets

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.text.format.DateFormat
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import com.teen.mywatchlist.R
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/** Release calendar widget (#501): the next episodes in a list, or one day at a time with
 * arrows (today and the next six days). What it shows follows the settings' filter. */
class CalendarWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        draw(context, manager, ids)
        // A widget without data yet: the running app writes it now.
        if (WidgetStore.snapshot(context) == null) HomeWidgets.changed(context) else HomeWidgets.planNext(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_DAY) {
            val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
            if (id == AppWidgetManager.INVALID_APPWIDGET_ID) return
            val day = (WidgetStore.day(context, id) + intent.getIntExtra(EXTRA_STEP, 0)).coerceIn(0, LAST_DAY)
            WidgetStore.setDay(context, id, day)
            draw(context, AppWidgetManager.getInstance(context), intArrayOf(id))
            return
        }
        super.onReceive(context, intent)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        for (id in ids) WidgetStore.forget(context, id)
    }

    override fun onEnabled(context: Context) = HomeWidgets.changed(context)

    override fun onDisabled(context: Context) = HomeWidgets.changed(context)

    companion object {
        const val ACTION_DAY = "com.teen.mywatchlist.WIDGET_DAY"
        const val EXTRA_STEP = "step"
        const val LAST_DAY = 6

        fun draw(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val snapshot = WidgetStore.snapshot(context)
            val texts = snapshot?.texts
            val byDay = snapshot?.byDay == true
            for (id in ids) {
                val views = RemoteViews(context.packageName, R.layout.widget_calendar)
                val day = WidgetStore.day(context, id)
                val title = when {
                    texts == null -> context.getString(R.string.widget_calendar_label)
                    byDay -> dayTitle(day, texts)
                    else -> texts.upcoming
                }
                views.setTextViewText(R.id.widget_calendar_title, title)
                views.setTextViewText(
                    R.id.widget_calendar_empty,
                    (if (byDay) texts?.emptyDay else texts?.empty) ?: context.getString(R.string.widget_calendar_label),
                )
                if (byDay) {
                    nav(context, views, id, R.id.widget_calendar_prev, -1, day > 0, texts?.previousDay)
                    nav(context, views, id, R.id.widget_calendar_next, 1, day < LAST_DAY, texts?.nextDay)
                } else {
                    views.setViewVisibility(R.id.widget_calendar_prev, View.GONE)
                    views.setViewVisibility(R.id.widget_calendar_next, View.GONE)
                }
                val service = Intent(context, CalendarWidgetService::class.java).apply {
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
                    data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
                }
                views.setRemoteAdapter(R.id.widget_calendar_list, service)
                views.setEmptyView(R.id.widget_calendar_list, R.id.widget_calendar_empty)
                views.setPendingIntentTemplate(R.id.widget_calendar_list, HomeWidgets.openTemplate(context))
                views.setOnClickPendingIntent(
                    R.id.widget_calendar_header, HomeWidgets.openApp(context, "calendar", id, 7_100 + id),
                )
                views.setOnClickPendingIntent(
                    R.id.widget_calendar_empty, HomeWidgets.openApp(context, "calendar", id, 7_100 + id),
                )
                manager.updateAppWidget(id, views)
                manager.notifyAppWidgetViewDataChanged(id, R.id.widget_calendar_list)
            }
        }

        /** An arrow of the day-by-day view: hidden (keeping its room) at the first and last day. */
        private fun nav(context: Context, views: RemoteViews, id: Int, view: Int, step: Int, enabled: Boolean, label: String?) {
            views.setViewVisibility(view, if (enabled) View.VISIBLE else View.INVISIBLE)
            views.setContentDescription(view, label ?: "")
            val intent = Intent(context, CalendarWidget::class.java).apply {
                action = ACTION_DAY
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
                putExtra(EXTRA_STEP, step)
            }
            val pending = PendingIntent.getBroadcast(
                context, 7_300 + id * 2 + (if (step > 0) 1 else 0), intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(view, pending)
        }

        fun locale(texts: WidgetTexts?): Locale =
            texts?.locale?.takeIf { it.isNotEmpty() }?.let { Locale.forLanguageTag(it.replace('_', '-')) } ?: Locale.getDefault()

        /** "Today", "Tomorrow", "Day after tomorrow", then "Saturday 12 December". */
        fun dayTitle(day: Int, texts: WidgetTexts): String = when (day) {
            0 -> texts.today
            1 -> texts.tomorrow
            2 -> texts.dayAfter
            else -> {
                val locale = locale(texts)
                val date = Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, day) }.time
                SimpleDateFormat(DateFormat.getBestDateTimePattern(locale, "EEEEdMMMM"), locale).format(date)
                    .replaceFirstChar { if (it.isLowerCase()) it.titlecase(locale) else it.toString() }
            }
        }

        /** Midnight starting the day [day] days after today, in milliseconds. */
        fun startOfDay(day: Int): Long = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            add(Calendar.DAY_OF_YEAR, day)
        }.timeInMillis
    }
}

class CalendarWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory = Rows(
        applicationContext,
        intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID),
    )

    private class Rows(private val context: Context, private val widgetId: Int) : RemoteViewsService.RemoteViewsFactory {
        private var rows: List<WidgetEpisode> = emptyList()
        private var texts: WidgetTexts? = null
        private var byDay = false

        override fun onCreate() {}
        override fun onDataSetChanged() {
            val snapshot = WidgetStore.snapshot(context)
            texts = snapshot?.texts
            byDay = snapshot?.byDay == true
            rows = when {
                snapshot == null -> emptyList()
                byDay -> {
                    val day = WidgetStore.day(context, widgetId)
                    snapshot.between(CalendarWidget.startOfDay(day), CalendarWidget.startOfDay(day + 1))
                }
                else -> snapshot.upcoming(System.currentTimeMillis())
            }.take(MAX_ROWS)
        }

        override fun onDestroy() {}
        override fun getCount() = rows.size
        override fun getViewTypeCount() = 1
        override fun getItemId(position: Int) = rows.getOrNull(position)?.let { it.malId * 10_000L + it.episode } ?: position.toLong()
        override fun hasStableIds() = true
        override fun getLoadingView(): RemoteViews? = null

        override fun getViewAt(position: Int): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_calendar_row)
            val e = rows.getOrNull(position) ?: return views
            val density = context.resources.displayMetrics.density
            val cover = HomeWidgets.cover(e.cover, (40 * density).toInt(), 1.42f, 6 * density)
            if (cover != null) views.setImageViewBitmap(R.id.widget_row_cover, cover)
            else views.setImageViewResource(R.id.widget_row_cover, R.drawable.widget_cover_placeholder)
            views.setTextViewText(R.id.widget_row_title, e.title)
            val label = String.format(texts?.episode ?: "Ep %d", e.episode)
            views.setTextViewText(R.id.widget_row_when, "$label · ${if (byDay) time(e.at) else whenText(e.at)}")
            views.setOnClickFillInIntent(
                R.id.widget_row,
                Intent().putExtra(HomeWidgets.EXTRA_PAYLOAD, "anime:${e.malId}"),
            )
            return views
        }

        private fun time(at: Long): String =
            SimpleDateFormat(if (DateFormat.is24HourFormat(context)) "HH:mm" else "h:mm a", CalendarWidget.locale(texts)).format(Date(at))

        /** "Today 18:30", "Tomorrow 01:00", "Wed 18:30". */
        private fun whenText(at: Long): String {
            val locale = CalendarWidget.locale(texts)
            val time = time(at)
            val day = Calendar.getInstance().apply { timeInMillis = at }
            val today = Calendar.getInstance()
            val days = dayIndex(day) - dayIndex(today)
            val dayText = when (days) {
                0 -> texts?.today ?: "Today"
                1 -> texts?.tomorrow ?: "Tomorrow"
                else -> SimpleDateFormat("EEE d", locale).format(Date(at))
                    .replaceFirstChar { if (it.isLowerCase()) it.titlecase(locale) else it.toString() }
            }
            return "$dayText $time"
        }

        private fun dayIndex(c: Calendar) = c.get(Calendar.YEAR) * 400 + c.get(Calendar.DAY_OF_YEAR)
    }

    private companion object {
        const val MAX_ROWS = 60
    }
}
