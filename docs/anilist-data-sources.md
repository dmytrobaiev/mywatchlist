# AniList tracker: data sources and network requests

State of branch `feat/anilist-rework`, January 1, 2027. This document lists the requests the
AniList tracker makes, the screen or section that triggers them, what is cached and where. The
MAL and Simkl equivalents are [anime-detail-data-sources.md](anime-detail-data-sources.md) and
[simkl-data-sources.md](simkl-data-sources.md).

AniList is its own app inside MyWatchList, on MAL's UI. It is a client of the user's AniList
account: lists live on AniList and every edit is written there. Its data comes from AniList's
GraphQL API; our meta server is used only for title logos. It never calls MAL, Jikan, Tenrai,
Simkl or Kitsu code or services (`test/units/anilist-rework-isolation/anilist_isolation_test.dart`
fails on such an import). AniList has no news, clubs, pictures gallery or episode synopses, so
those sections do not exist.

## 1. Sources

| Source | Address | What it gives |
|---|---|---|
| **AniList GraphQL** | `graphql.anilist.co` | Everything: titles, lists and edits, characters, staff, studios, relations, reviews, recommendations, forum, activity, notifications, users, statistics, airing schedules |
| **meta.mywatchlist** | `meta.mywatchlist.goddivor.dev/art/anilist/{id}` | Title logos only (`logo`, `logos`) |
| **Images** | `s4.anilist.co`, streaming sites | Covers, banners, avatars, streaming episode thumbnails |
| **Bundled** | `assets/images/anilist_explore/` | Explore category pictures (AniList titles picked by hand, `tools/anilist_explore_images/`) |

### Shared plumbing

| Piece | Behaviour |
|---|---|
| `AnilistGraphql` (`anilist_graphql.dart`) | `query`, `batch` (aliases in one request) and `mutate`. Reads are retried on network failure, writes never replayed. Debug and profile builds log each request (`adb logcat \| grep anilist-req`) |
| `AnilistRateLimiter` | App-wide token bucket on AniList's limit (30 a minute today, read from `X-RateLimit-Limit` / `Remaining`). **A batch costs one token per alias**, as AniList charges it. A 429 pauses every call until `Retry-After` |
| `AnilistViewer` (`anilist_viewer.dart`) | One shared `Viewer` read (id, name, unread count, options, list options) for the bell, the adult option, quick add, the title language and the list owner. Unread count reused 1 min, options 1 h; dropped after a settings change and on sign-out |
| `AnilistDiskCache` (`anilist_disk_cache.dart`) | The AniList rows of the app's SQLite `query_cache` table (tracker `anilist`), like MAL's `CacheManager`. Keys carry the user, title language and adult setting. Deleted on sign-out only: switching the active tracker keeps them |
| `AnilistArtClient` (`meta/anilist_art_client.dart`) | `/art/anilist/{id}` logos, session cache |

## 2. Home

Sections load when they come near the screen; sections that load together share one batched
request. Each answer is kept in memory and on disk for its max age (30 min to 1 h; 3 min for
personal rows). Pull to refresh asks again.

| Section | Request |
|---|---|
| Airing today, Airing this week | `Page.airingSchedules` by time window (the week: the user's titles, key stable across runs) |
| Continue watching, Recently updated | The user's list (no extra request) |
| Trending, This season, Next season, Top, Popular, Upcoming | `Page.media` with the matching sort and filters, card fields only |
| Recommended for you, Recent reviews, Recent recommendations | `Page.recommendations` / `Page.reviews` |
| Activity of people you follow | `Page.activities(isFollowing)` |
| Birthdays, Forum | `Page.characters/staff(isBirthday)`, `Page.threads` |

The layout (sections, order, media type, format, count, card size) is the user's own
(`anilist_home_preferences`, settings page `openAnilistHomeSettings`).

## 3. List and edits

```mermaid
flowchart LR
    read([List read]) --> mem{In memory,<br/>under 1 min?}
    mem -- yes --> shown([Shown])
    mem -- no --> disk{Saved on device?}
    disk -- no --> full[MediaListCollection<br/>whole list, 500 per chunk]
    disk -- yes --> show2([Shown at once]) --> old{Older than 1 min?}
    old -- yes --> delta[One delta batch: entries changed since,<br/>airing titles, entry count]
    delta -- too many changes, count mismatch,<br/>last full read over 24 h --> full
```

- The saved list is split in rows of at most 300 entries / 512 KB (Android cannot read a row over
  about 2 MB); a missing part means a full read.
- Only a pull to refresh forces a full read; coming back to the tab sends nothing.
- Writes: `SaveMediaListEntry` (the edit sheet saves once, on Save; quick add and +1),
  `UpdateMediaListEntries` (bulk edit), `DeleteMediaListEntry`. The saved copy follows each write.
- The "+" corner of every title card reads its status from the shared list status cache: it
  sends no request.

## 4. Title page

| Moment | Requests |
|---|---|
| Open | 1 batched read (media, the user's entry, first characters and staff, relations, recommendations, stats, aired schedule, threads), plus the logo from the meta server |
| Scrolling to the bottom | +1 (recent activity of the title) |
| Opened again (30 min, also after a restart) | 0 |
| "View all" characters / staff | 0 until the end of the list, then one per page; the full cast asks every voice actor language at once |
| Episode | Native sheet from the streaming episodes and the airing schedule (no request) |

### Watch order and graph

```mermaid
flowchart LR
    ask([Watch order]) --> mem{Memory}
    mem -- miss --> disk{Disk, 3 days}
    disk -- miss --> walk[Page.media id_in: up to 50 titles<br/>and two relation levels per request]
    walk -- each answer --> live([Shown as it comes,<br/>'Found N titles'])
    walk -- 429 or error --> partial[Partial: shown, never saved]
```

At most 120 titles. Measured: Fate/Zero 6 requests for 72 titles (before: 36 tokens and a 429);
Bakemonogatari first screen after 1.5 s, complete (25 anime) after about 8 s. The graph reuses
the same answers, with MAL's edge rules (one edge per related pair).

## 5. Other screens

| Screen | Requests | Kept |
|---|---|---|
| Search | Debounced autocomplete (nothing under 2 letters, stale answers ignored), then `Page.media` sorted by popularity (AniList's `SEARCH_MATCH` ranks badly); characters, staff, studios, users | 10 min per text |
| Search home | None (history on the device, bundled category pictures) | |
| Explore | 0 on open; the strips at the bottom load together in 1 request when reached | 30 min |
| Character, staff, studio | 1 on open | 30 min, also on disk |
| Profile | 3 (profile, follow counts, first stats block); History adds 1 | 30 min, also on disk |
| Calendar | 2 per month (3 pages each), +1 for "My titles" | 30 min |
| Notifications | Inbox read when opened; "Mark all as read" | |

## 6. Measured on the emulator (profile build, request log)

| Situation | Requests |
|---|---|
| Restart of the app, AniList home | 4: the shared Viewer read and 3 airing schedule pages of the reminders (shared with MAL's notification code, to reduce separately) |
| Coming back to the list tab, home, Explore | 0 |
| Title page opened, then again | 1, then 0 |
| Watch order of a franchise already walked | 0 |
