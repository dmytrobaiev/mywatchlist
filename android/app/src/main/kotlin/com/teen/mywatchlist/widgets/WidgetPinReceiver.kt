package com.teen.mywatchlist.widgets

import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Called by the launcher once the user accepted an anime widget pinned from the app: the
 * widget learns its anime. */
class WidgetPinReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val malId = intent.getIntExtra(EXTRA_MAL_ID, 0)
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID || malId <= 0) return
        val anime = PinnedAnime(malId, intent.getStringExtra(EXTRA_TITLE) ?: "", intent.getStringExtra(EXTRA_COVER),
            intent.getStringExtra(EXTRA_STYLE) ?: "card")
        // An episode already out when it was pinned is not new.
        val seen = WidgetStore.snapshot(context)?.lastAired(malId, System.currentTimeMillis())
        WidgetStore.pin(context, widgetId, anime, seen)
        AnimeWidget.draw(context, AppWidgetManager.getInstance(context), widgetId)
        HomeWidgets.changed(context)
    }

    companion object {
        const val ACTION = "com.teen.mywatchlist.WIDGET_PINNED"
        const val EXTRA_MAL_ID = "mal_id"
        const val EXTRA_TITLE = "title"
        const val EXTRA_COVER = "cover"
        const val EXTRA_STYLE = "style"
    }
}
