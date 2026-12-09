package com.teen.mywatchlist.widgets

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import com.teen.mywatchlist.MainActivity

/** Shared pieces of the home screen widgets (#501). */
object HomeWidgets {
    const val ACTION_OPEN = "com.teen.mywatchlist.WIDGET_OPEN"
    const val EXTRA_PAYLOAD = "mwl_widget_payload"
    const val EXTRA_WIDGET = "mwl_widget_id"
    private const val ACTION_TICK = "com.teen.mywatchlist.WIDGET_TICK"

    /** Opens the app on [payload] (`anime:<id>`, `calendar`, routed like a notification). */
    fun openApp(context: Context, payload: String, widgetId: Int, request: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = ACTION_OPEN
            putExtra(EXTRA_PAYLOAD, payload)
            putExtra(EXTRA_WIDGET, widgetId)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context, request, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** Template of the calendar rows' taps (each row fills in its payload). */
    fun openTemplate(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = ACTION_OPEN
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val mutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        return PendingIntent.getActivity(
            context, 7_000, intent, PendingIntent.FLAG_UPDATE_CURRENT or mutable,
        )
    }

    fun ids(context: Context, provider: Class<*>): IntArray =
        AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, provider))

    fun count(context: Context) =
        ids(context, CalendarWidget::class.java).size + ids(context, AnimeWidget::class.java).size

    /** A widget was added or removed: the background job follows, the running app refreshes. */
    fun changed(context: Context) {
        val count = count(context)
        WidgetStore.setActive(context, count > 0)
        if (count > 0) HomeWidgetsChannel.current?.askRefresh()
        planNext(context)
    }

    /** Draws every widget again from the latest snapshot, and plans the next update. */
    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val calendars = ids(context, CalendarWidget::class.java)
        if (calendars.isNotEmpty()) {
            CalendarWidget.draw(context, manager, calendars)
        }
        val animes = ids(context, AnimeWidget::class.java)
        for (id in animes) AnimeWidget.draw(context, manager, id)
        planNext(context)
    }

    /** Wakes the widgets when the next episode airs (the calendar drops it, a badge may show). */
    fun planNext(context: Context) {
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val tick = PendingIntent.getBroadcast(
            context, 7_001,
            Intent(context, WidgetTickReceiver::class.java).setAction(ACTION_TICK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        alarms.cancel(tick)
        if (count(context) == 0) return
        val airing = WidgetStore.snapshot(context)?.nextChange(System.currentTimeMillis())?.plus(60_000)
        // The calendar moves to the next day at midnight.
        val midnight = if (ids(context, CalendarWidget::class.java).isNotEmpty()) CalendarWidget.startOfDay(1) + 5_000 else null
        val next = listOfNotNull(airing, midnight).minOrNull() ?: return
        // Inexact (no exact-alarm permission): Android may deliver it a few minutes late.
        alarms.set(AlarmManager.RTC, next, tick)
    }

    /** The cover at [path], cut to [width] px wide with rounded corners; null when missing. */
    fun cover(path: String?, width: Int, ratio: Float, radius: Float): Bitmap? {
        if (path.isNullOrEmpty()) return null
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            if (bounds.outWidth <= 0) return null
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= width) sample *= 2
            val source = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
                ?: return null
            val height = (width * ratio).toInt()
            val out = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val scale = maxOf(width / source.width.toFloat(), height / source.height.toFloat())
            val matrix = android.graphics.Matrix().apply {
                setScale(scale, scale)
                postTranslate((width - source.width * scale) / 2f, (height - source.height * scale) / 2f)
            }
            val shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            shader.setLocalMatrix(matrix)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply { this.shader = shader }
            Canvas(out).drawRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), radius, radius, paint)
            out
        } catch (e: Exception) {
            null
        }
    }
}

/** The alarm of [HomeWidgets.planNext]. */
class WidgetTickReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = HomeWidgets.updateAll(context)
}
