# Kitsu tracker: data sources and network requests

State of branch `feat/kitsu-rework`, January 1, 2027. This document lists the requests the Kitsu
tracker makes, the screen or section that triggers them, what is cached and where. The other
trackers' maps: [anime-detail-data-sources.md](anime-detail-data-sources.md) (MAL),
[anilist-data-sources.md](anilist-data-sources.md), [simkl-data-sources.md](simkl-data-sources.md).

Kitsu is its own app inside MyWatchList, on MAL's UI. It is a client of the user's Kitsu account
and uses Kitsu's API only: no meta server (not even logos), no TMDB, no MAL, AniList, Simkl, Jikan,
Tenrai or LiveChart code or service (`test/units/kitsu-rework-foundation/kitsu_isolation_test.dart`).
What Kitsu does not have is not shown: no airing schedule (only a sparse `nextRelease`), no
recommendations, no logos, no pictures gallery; reviews are frozen since 2019 (reactions replace
them); recent titles can have no cast or staff.

## 1. Sources

| Source | Address | What it gives |
|---|---|---|
| **Kitsu GraphQL** | `kitsu.app/api/graphql` | Title pages in one request, trending, the user's current list, profile tabs, person voices, writes to the list and favourites |
| **Kitsu JSON:API** | `kitsu.app/api/edge` | Catalogue (sorted and filtered lists, search), library entries (500 per page), rating histogram, character voices, notifications, feeds, follows, bulk list writes |
| **Images** | `media.kitsu.app` | Posters, covers, episode thumbnails, avatars. Characters and people use the **original** picture: Kitsu's resized copies of those are broken |
| **Bundled** | `assets/images/kitsu_explore/` | Explore category and ranking pictures (Kitsu titles picked by hand, `tools/kitsu_explore_images/`) |

### Shared plumbing

| Piece | Behaviour |
|---|---|
| `KitsuTransport` (`kitsu_transport.dart`) | Both clients. Reads retried once on a network failure, writes never replayed; a 429 pauses every call for `Retry-After`. Debug and profile builds log each request with its query (`adb logcat \| grep kitsu-req`) |
| `KitsuViewer` (`kitsu_viewer.dart`) | One shared account read (id, name, avatar, cover, title language, rating system, adult filter), 1 h in memory, 7 days on disk |
| `KitsuDiskCache` + `kitsuCached` | Kitsu rows of the app's SQLite `query_cache` (tracker `kitsu`), memory → disk → network with in-flight sharing. Keys carry the user, title language and adult filter; deleted on Kitsu sign-out only |
| `KitsuTitleCard` | MAL's title card with the status / "+" corner, fed by the shared list status cache (no request to show it) |

## 2. Home

Sections load near the screen; sections that load together share one request; every answer is kept
in memory and on disk (30 min to 1 h, personal rows a few minutes). Kitsu's GraphQL cannot sort or
filter the catalogue, so season and chart rows are one JSON:API request each (card fields only).

| Section | Request |
|---|---|
| Continue watching / reading | GraphQL `currentProfile.library.current` (with the next unit) |
| Airing this week | The user's current and planned titles' `nextRelease` and last episodes' air dates |
| Trending, trending with people you follow | GraphQL `globalTrending` / `localTrending`, batched |
| This season, next season, top, popular, upcoming, currently airing | JSON:API `/anime` or `/manga` with filters and sort |
| Favourite categories | `/trending` in the category |
| Following activity, news, reactions | `/feeds/timeline/:me`, group 596 feed, `/media-reactions` |

Measured on the emulator, app restart on Kitsu: **4 requests** (the bell's notifications, the
reminders' list read, the following activity, the current list); the rest of the home from disk.

## 3. List and edits

- Library entries are read 500 per page with sparse fields; each list is saved in SQLite in rows of at
  most 300 entries / 512 KB. A cold start shows the saved list; older than 5 minutes, one delta read
  (`filter[since]`) plus the counts; a full read only on pull to refresh, on removals or once a day.
- Edit sheet: one PATCH with the changed fields; a new title is added first.
- Bulk: status in ONE `PATCH /library-entries/_bulk`, removal in ONE `DELETE /library-entries/_bulk`;
  rating or private one PATCH per title.
- Reminders (`airingCandidates`): Watching and Plan to watch in one 500-entry request, reused 1 h.

## 4. Title page

| Moment | Requests |
|---|---|
| Open | 1 GraphQL (media, titles, categories, relations, episodes, staff, reactions, posts, quotes, the user's entry) + 1 JSON:API favourite check when signed in |
| Characters section reached | +1 JSON:API (`/{kind}/{id}/characters?include=character,voices.person`: Kitsu's GraphQL returns no character voices) |
| Score stats reached | +1 JSON:API (`ratingFrequencies`) |
| Opened again (30 min, also after a restart) | 0 |

Watch order: Kitsu's `mediaRelationships` walked two levels per GraphQL request (Attack on Titan: 32
titles in 3 requests), saved 3 days; the graph reuses it with MAL's edge rules. The Related link shows
the franchise size once walked.

## 5. Other screens

| Screen | Requests | Kept |
|---|---|---|
| Search | Debounced autocomplete (2 letters, stale answers dropped); text results sorted by members (Kitsu's relevance puts obscure titles first); people by exact name (Kitsu has no people search) | 10 min |
| Search home | None | |
| Explore | 0 above the bottom strips; the strips in 1 GraphQL request when reached | 30 min |
| Character, person, company | 1 on open | 30 min, also on disk |
| Profile | 1 (own), 2 (another user: + follow state); each tab's first page 1 | 30 min |
| Calendar | "My titles" 2 (library + last episodes), "All anime" +5 | cached |
| Feed, groups, posts | 1 per page (+1 for likes when signed in) | cached |
| Notifications | First page shared by the bell and the inbox, at most once a minute | 1 min |
