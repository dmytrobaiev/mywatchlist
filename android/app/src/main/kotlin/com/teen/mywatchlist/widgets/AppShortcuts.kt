package com.teen.mywatchlist.widgets

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import com.teen.mywatchlist.MainActivity
import com.teen.mywatchlist.R

/**
 * The shortcuts of a long press on the app icon (#421), set by the app for the active tracker
 * in its language. Each one opens the app like a widget tap: [HomeWidgets.ACTION_OPEN] with a
 * payload the app routes (`mylist`, `calendar`, `search`, `messages`). The launcher lets the
 * user drag one onto the home screen.
 */
object AppShortcuts {
    /** [items]: `id`, `label`, `payload`, in order. */
    fun set(context: Context, items: List<Map<String, String>>) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        val manager = context.getSystemService(ShortcutManager::class.java) ?: return
        val max = manager.maxShortcutCountPerActivity
        val shortcuts = items.take(max).mapIndexedNotNull { rank, item ->
            val id = item["id"] ?: return@mapIndexedNotNull null
            val label = item["label"] ?: return@mapIndexedNotNull null
            val payload = item["payload"] ?: return@mapIndexedNotNull null
            val intent = Intent(context, MainActivity::class.java).apply {
                action = HomeWidgets.ACTION_OPEN
                putExtra(HomeWidgets.EXTRA_PAYLOAD, payload)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            ShortcutInfo.Builder(context, id)
                .setShortLabel(label)
                .setLongLabel(label)
                .setRank(rank)
                .setIcon(Icon.createWithResource(context, icon(id)))
                .setIntent(intent)
                .build()
        }
        try {
            // A shortcut dragged to the home screen and offered again is enabled first (a
            // disabled one cannot be set); one no longer offered (Messages after leaving
            // MyAnimeList) is greyed out instead of opening a page without an account.
            val ids = shortcuts.map { it.id }.toSet()
            val pinned = manager.pinnedShortcuts
            val back = pinned.filter { !it.isEnabled && it.id in ids }.map { it.id }
            if (back.isNotEmpty()) manager.enableShortcuts(back)
            manager.dynamicShortcuts = shortcuts
            manager.updateShortcuts(shortcuts)
            val gone = pinned.filter { it.isEnabled && it.id !in ids }.map { it.id }
            if (gone.isNotEmpty()) manager.disableShortcuts(gone)
        } catch (_: IllegalStateException) {
            // Rate-limited while the app is in the background: the next start sets them.
        } catch (_: IllegalArgumentException) {
            // An id the launcher holds as immutable: keep the shortcuts it has.
        }
    }

    private fun icon(id: String) = when (id) {
        "calendar" -> R.drawable.shortcut_calendar
        "search" -> R.drawable.shortcut_search
        "messages" -> R.drawable.shortcut_messages
        else -> R.drawable.shortcut_list
    }
}
