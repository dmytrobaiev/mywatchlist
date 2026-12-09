package com.teen.mywatchlist.widgets

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import com.teen.mywatchlist.R

/**
 * Anime widget (#501): the cover and the name of one anime, opening its page. When the anime is
 * in the user's list and an episode aired since the user last opened it from here, a badge shows
 * the episode ("Ep 9"). Pinned from the anime page's menu ([WidgetPinReceiver]), in one of three
 * styles: `card` (the cover and the name), `cover` (the cover alone) or `round` (a round icon and
 * the name, like an app).
 */
class AnimeWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) draw(context, manager, id)
        HomeWidgets.planNext(context)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        for (id in ids) WidgetStore.forget(context, id)
    }

    override fun onEnabled(context: Context) = HomeWidgets.changed(context)

    override fun onDisabled(context: Context) = HomeWidgets.changed(context)

    companion object {
        /** The episode the badge shows, or null. */
        fun badge(context: Context, widgetId: Int, malId: Int): Int? {
            val snapshot = WidgetStore.snapshot(context) ?: return null
            if (malId !in snapshot.inList) return null
            val aired = snapshot.lastAired(malId, System.currentTimeMillis()) ?: return null
            return if (aired > WidgetStore.seen(context, widgetId)) aired else null
        }

        fun draw(context: Context, manager: AppWidgetManager, widgetId: Int) {
            val anime = WidgetStore.anime(context, widgetId)
            if (anime == null) {
                val views = RemoteViews(context.packageName, R.layout.widget_anime)
                // Added from the widget list: it does not know which anime yet.
                val hint = WidgetStore.snapshot(context)?.texts?.pickAnime?.ifEmpty { null }
                    ?: context.getString(R.string.widget_anime_description)
                views.setImageViewResource(R.id.widget_anime_cover, R.drawable.widget_cover_placeholder)
                views.setTextViewText(R.id.widget_anime_title, hint)
                views.setViewVisibility(R.id.widget_anime_badge, View.GONE)
                views.setOnClickPendingIntent(R.id.widget_anime_root, HomeWidgets.openApp(context, "", widgetId, 7_200 + widgetId))
                manager.updateAppWidget(widgetId, views)
                return
            }
            val views = styled(context, anime.style, anime.title, anime.cover)
            val episode = badge(context, widgetId, anime.malId)
            if (episode != null) {
                val format = WidgetStore.snapshot(context)?.texts?.episode ?: "Ep %d"
                views.setTextViewText(R.id.widget_anime_badge, String.format(format, episode))
                views.setViewVisibility(R.id.widget_anime_badge, View.VISIBLE)
            } else {
                views.setViewVisibility(R.id.widget_anime_badge, View.GONE)
            }
            views.setOnClickPendingIntent(
                R.id.widget_anime_root,
                HomeWidgets.openApp(context, "anime:${anime.malId}", widgetId, 7_200 + widgetId),
            )
            manager.updateAppWidget(widgetId, views)
        }

        /** The views of [style] with the anime's cover and name, no badge. */
        private fun styled(context: Context, style: String, title: String, cover: String?): RemoteViews {
            val density = context.resources.displayMetrics.density
            val (layout, bitmap) = when (style) {
                "cover" -> R.layout.widget_anime_cover to HomeWidgets.cover(cover, (104 * density).toInt(), 1.42f, 14 * density)
                "round" -> R.layout.widget_anime_round to HomeWidgets.cover(cover, (60 * density).toInt(), 1f, 30 * density)
                else -> R.layout.widget_anime to HomeWidgets.cover(cover, (84 * density).toInt(), 1.42f, 12 * density)
            }
            val views = RemoteViews(context.packageName, layout)
            if (bitmap != null) views.setImageViewBitmap(R.id.widget_anime_cover, bitmap)
            else views.setImageViewResource(R.id.widget_anime_cover, R.drawable.widget_cover_placeholder)
            views.setTextViewText(R.id.widget_anime_title, title)
            views.setContentDescription(R.id.widget_anime_root, title)
            views.setViewVisibility(R.id.widget_anime_badge, View.GONE)
            return views
        }

        /** The widget as it will look, for the launcher's dialog. */
        fun preview(context: Context, title: String, cover: String?, style: String) = styled(context, style, title, cover)

        /** The user opened the anime from the widget: its new episode is seen. */
        fun markSeen(context: Context, widgetId: Int) {
            val anime = WidgetStore.anime(context, widgetId) ?: return
            val aired = WidgetStore.snapshot(context)?.lastAired(anime.malId, System.currentTimeMillis()) ?: return
            if (aired > WidgetStore.seen(context, widgetId)) {
                WidgetStore.setSeen(context, widgetId, aired)
                draw(context, AppWidgetManager.getInstance(context), widgetId)
            }
        }
    }
}
