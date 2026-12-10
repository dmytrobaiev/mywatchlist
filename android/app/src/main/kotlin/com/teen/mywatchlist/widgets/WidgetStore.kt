package com.teen.mywatchlist.widgets

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONObject

/** One episode of the snapshot the app writes (#501). */
data class WidgetEpisode(
    val malId: Int,
    val title: String,
    val cover: String?,
    val episode: Int,
    val at: Long,
    /** Passes the calendar's filter (the others are the list's, for the badges). */
    val show: Boolean = true,
)

/** The texts of the widgets, translated by the app. */
data class WidgetTexts(
    val upcoming: String,
    val empty: String,
    val emptyDay: String,
    val today: String,
    val tomorrow: String,
    val dayAfter: String,
    val previousDay: String,
    val nextDay: String,
    val episode: String,
    val pickAnime: String,
    val locale: String,
)

/** What the widgets show: written by the app (in the foreground and by its background job) in
 * Flutter's shared preferences, read here at every update. */
class WidgetSnapshot(
    val episodes: List<WidgetEpisode>,
    val inList: Set<Int>,
    val texts: WidgetTexts,
    /** `list` (the next episodes) or `day` (one day at a time). */
    val view: String = "list",
) {
    val byDay get() = view == "day"

    /** The calendar's episodes still to air, the earliest first. */
    fun upcoming(now: Long) = episodes.filter { it.show && it.at > now }.sortedBy { it.at }

    /** The calendar's episodes airing in [[from], [until]), aired or not. */
    fun between(from: Long, until: Long) =
        episodes.filter { it.show && it.at >= from && it.at < until }.sortedBy { it.at }

    /** The last aired episode of [malId], or null. */
    fun lastAired(malId: Int, now: Long) =
        episodes.filter { it.malId == malId && it.at <= now }.maxOfOrNull { it.episode }

    /** The next airing time after [now], to update the widgets then. */
    fun nextChange(now: Long) = episodes.filter { it.at > now }.minOfOrNull { it.at }

    companion object {
        fun parse(json: String?): WidgetSnapshot? {
            if (json.isNullOrEmpty()) return null
            return try {
                val root = JSONObject(json)
                val list = root.optJSONArray("episodes")
                val episodes = ArrayList<WidgetEpisode>()
                if (list != null) {
                    for (i in 0 until list.length()) {
                        val e = list.optJSONObject(i) ?: continue
                        episodes.add(
                            WidgetEpisode(
                                malId = e.optInt("id"),
                                title = e.optString("title"),
                                cover = e.optString("cover").ifEmpty { null },
                                episode = e.optInt("episode"),
                                at = e.optLong("at"),
                                show = e.optBoolean("show", true),
                            )
                        )
                    }
                }
                val ids = root.optJSONArray("inList")
                val inList = HashSet<Int>()
                if (ids != null) for (i in 0 until ids.length()) inList.add(ids.optInt(i))
                val t = root.optJSONObject("texts") ?: JSONObject()
                WidgetSnapshot(
                    episodes,
                    inList,
                    WidgetTexts(
                        upcoming = t.optString("upcoming", "Upcoming episodes"),
                        empty = t.optString("empty", "No upcoming episode"),
                        emptyDay = t.optString("emptyDay", "No episode that day"),
                        today = t.optString("today", "Today"),
                        tomorrow = t.optString("tomorrow", "Tomorrow"),
                        dayAfter = t.optString("dayAfter", "Day after tomorrow"),
                        previousDay = t.optString("previousDay", "Previous day"),
                        nextDay = t.optString("nextDay", "Next day"),
                        episode = t.optString("episode", "Ep %d"),
                        pickAnime = t.optString("pickAnime", ""),
                        locale = t.optString("locale", ""),
                    ),
                    root.optString("view", "list"),
                )
            } catch (e: Exception) {
                null
            }
        }
    }
}

/** A pinned anime widget: which anime, and how it looks (`card`: cover and name; `cover`: the
 * cover alone). */
data class PinnedAnime(val malId: Int, val title: String, val cover: String?, val style: String = "card")

object WidgetStore {
    /** The app's shared preferences (shared_preferences' legacy file, keys prefixed "flutter."). */
    private fun flutter(context: Context): SharedPreferences =
        context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

    private fun own(context: Context): SharedPreferences =
        context.getSharedPreferences("mwl_home_widgets", Context.MODE_PRIVATE)

    const val SNAPSHOT_KEY = "flutter.home_widgets_snapshot_v1"

    /** Tells the app's background job whether widgets are on the home screen. */
    fun setActive(context: Context, active: Boolean) {
        flutter(context).edit().putBoolean("flutter.home_widgets_active_v1", active).apply()
    }

    fun snapshot(context: Context) = WidgetSnapshot.parse(flutter(context).getString(SNAPSHOT_KEY, null))

    fun pin(context: Context, widgetId: Int, anime: PinnedAnime, seen: Int?) {
        own(context).edit()
            .putInt("anime_$widgetId", anime.malId)
            .putString("title_$widgetId", anime.title)
            .putString("cover_$widgetId", anime.cover)
            .putString("style_$widgetId", anime.style)
            .putInt("seen_$widgetId", seen ?: 0)
            .apply()
    }

    fun anime(context: Context, widgetId: Int): PinnedAnime? {
        val p = own(context)
        val id = p.getInt("anime_$widgetId", 0)
        if (id <= 0) return null
        return PinnedAnime(
            id, p.getString("title_$widgetId", "") ?: "", p.getString("cover_$widgetId", null),
            p.getString("style_$widgetId", "card") ?: "card",
        )
    }

    fun seen(context: Context, widgetId: Int) = own(context).getInt("seen_$widgetId", 0)

    fun setSeen(context: Context, widgetId: Int, episode: Int) {
        own(context).edit().putInt("seen_$widgetId", episode).apply()
    }

    /** The day a calendar widget shows, in days after today (day by day). */
    fun day(context: Context, widgetId: Int) = own(context).getInt("day_$widgetId", 0)

    fun setDay(context: Context, widgetId: Int, day: Int) {
        own(context).edit().putInt("day_$widgetId", day).apply()
    }

    fun forget(context: Context, widgetId: Int) {
        own(context).edit()
            .remove("anime_$widgetId").remove("title_$widgetId")
            .remove("cover_$widgetId").remove("style_$widgetId")
            .remove("seen_$widgetId").remove("day_$widgetId")
            .apply()
    }
}
