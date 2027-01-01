# Simkl tracker: data sources and network requests

State of branch `fix/simkl-audit`, January 1, 2027. This document lists every request the Simkl
tracker makes, the screen or section that triggers it, what it caches and the fallback used when the
first source fails. The MAL equivalent is [anime-detail-data-sources.md](anime-detail-data-sources.md).

Simkl is its own app inside MyWatchList, on MAL's UI. Its data only comes from Simkl (API, CDN,
simkl.com) and from TMDB through our meta server: never MAL, Jikan, Tenrai, AniList or LiveChart,
even for anime. Clubs, News and User Updates have no Simkl source and do not exist on Simkl pages.
Tests enforce the import rules (`test/units/simkl-detail/no_mal_imports_test.dart`,
`test/units/simkl-relations/no_mal_imports_test.dart`, `test/units/simkl-home/simkl_home_isolation_test.dart`).

## 1. Sources

| Source | Address | What it gives |
|---|---|---|
| **Simkl API** | `api.simkl.com` | Title records, episodes, search, genre browse, premieres, best, the user's lists, ratings, playback, stats, custom lists, every write (list, score, episodes, check-in) |
| **Simkl CDN** | `data.simkl.in` | Trending files (`/discover/trending/{kind}/{window}_100.json`) and airing calendars (`/calendar/v2/{tv,anime,movie_release}.json`), free and not counted against the quota |
| **simkl.com** (scraping) | `simkl.com/{tv,anime,movies}/{id}/{slug}` | Title page (watchers, counters, first reviews, tags, links, studios, producers, licensors), `reviews/`, `comments/`, `memos/`, episode pages (other titles, rating, network, reactions) |
| **meta.mywatchlist** (our server) | `meta.mywatchlist.goddivor.dev` | `/tmdb/movie/:id`, `/tmdb/tv/:id`, `/tmdb/tv/:id/season/:n`, `/tmdb/person/:id`, `/tmdb/list/:feed`, `/tmdb/search/person`; `/art/simkl/:id` (logos and banner). The TMDB token stays on the server |
| **Images** | `simkl.in`, `image.tmdb.org`, `eu.simkl.in/emoji` | Posters, fanart, episode stills, TMDB pictures, reaction emoji |

### Shared plumbing

| Piece | Behaviour |
|---|---|
| `SimklHttp.shared` (`simkl_http.dart`) | One HTTP client for the API, the CDN and simkl.com; a request is aborted when its timeout expires |
| `SimklClient` (`simkl_client.dart`) | Sends the client id, app name and version on every call. Signed-in reads: 45 s overall deadline with retries; writes: 30 s; public reads: 25 s. Retries only on transport errors (up to 8), writes only when idempotent. A 429 blocks every Simkl call until `Retry-After` (else 15 s × 2ⁿ, at most 10 min). Bodies over 32 KB are decoded off the UI isolate |
| `/users/settings` | Title language of the profile, asked once per app run (4 s timeout, 2 min wait after a failure), reset on sign-out |
| `/sync/activities` | One request serves the three lists; shared while it runs and for 3 s after; dropped by any write |
| `SimklWebClient` (`scrapper/simkl_web_client.dart`) | One simkl.com request per second for the whole app. The first 403 (Cloudflare) switches the session to a hidden WebView (`SimklBrowserPage`) that clears the challenge once and reads pages by same-origin `fetch`. After a failed challenge, pages fail at once for 10 min |
| `SimklTmdbClient` (`tmdb/simkl_tmdb_client.dart`) | Own HTTP client, 15 s timeout, `lang` on every route. A title bundle is decoded and parsed in a background isolate. Session caches: 48 raw answers, 24 titles, 24 people (keys include the language); concurrent asks share one request |
| `SimklTmdbLookup` | TMDB id → Simkl title with `/search/id?tmdb=` (signed-in, else public); kept for the session |

## 2. Home page

```mermaid
flowchart TD
    open([Home opens]) --> lang[/users/settings<br/>once per run, signed in]
    open --> rows{Row built?<br/>rows load near the screen}
    rows --> air[Airing today:<br/>CDN calendar]
    air -- CDN fails --> airapi[API /tv or /anime/airing]
    rows --> week[Airing this week:<br/>CDN calendar]
    rows --> up[Up next: lists + /sync/playback<br/>+ CDN calendar]
    up -- show without next_to_watch_info --> eps[API /tv/episodes/id]
    rows --> trend[Trending: CDN today_100]
    trend -- CDN fails --> trendapi[API /kind/trending]
    rows --> prem[Premieres, Soon, Best: API]
    rows --> tmdb[TMDB rows: meta /tmdb/list/feed]
    rows --> planned[Planned: the user's list]
```

| Row | Request | Kept |
|---|---|---|
| Airing today | CDN calendar (tv + anime for "All"), joined with the lists; API `/airing?date=` when the CDN fails (no fallback for movies) | 30 min, key has the language and the day |
| Airing this week | CDN calendar, rolling 7 days from today (Simkl's calendar has no past episodes); no API fallback | 30 min, key has the language and the day |
| Up next | `entries()` + `/sync/playback/{shows,anime}` + CDN calendar; `/tv/episodes/{id}` for a show Simkl gives no next episode for. The one-tap mark posts `/sync/history` | 3 min |
| Planned and other personal rows | The user's list, no extra request | 3 min |
| Trending | CDN `today_100`; API `/{kind}/trending` when the CDN fails | 30 min |
| Premieres, Soon, Best | API `/{kind}/premieres/new`, `/premieres/soon`, `/best/{filter}` (signed-in, else public) | 30 min |
| TMDB rows (trending people, popular movies…) | meta `/tmdb/list/{feed}?page=`, up to 3 pages | 30 min |

The layout (sections, order, kinds, TMDB feeds) is the user's, stored locally. Pull to refresh drops
the kept rows, the lists, the CDN answers and the TMDB list pages; the spinner stays until the three
lists are read again (at least 600 ms, at most 10 s).

Cold open, signed in, every row scrolled through (default layout): about **16** Simkl API requests
(settings 1, activities 1, lists 3, community scores 3, playback 2, premieres 2, soon 2, best 2),
plus `/tv/episodes` for some shows, **5** CDN files and **2** meta requests. Rows never scrolled
into view ask nothing.

## 3. List tab and writes

```mermaid
flowchart LR
    read([List read]) --> fresh{Read less than<br/>3 min ago?}
    fresh -- yes --> mem[Memory]
    fresh -- no --> act[/sync/activities/]
    act -- same stamp, nothing written --> mem
    act -- changes, no removal --> delta[/sync/all-items/kind?date_from=stamp<br/>merged in/]
    act -- removal, first load, other account --> full[/sync/all-items/kind/]
    act -- fails --> full
```

- One `SimklListService` per kind, shared by the List tab, the home, the profile, the calendar, the
  title page and notifications. Parsed off the UI isolate.
- Community score: `/ratings/{kind}?user_watchlist=…`, kept 12 h, asked again only for new titles
  (at most once every 10 min); a failure only hides the scores.
- Airing countdown on list rows: the CDN calendar of shows and anime (Simkl only; no LiveChart or
  AniList).
- The List tab follows entries changed elsewhere in the app through the shared status cache.

| Action | Request |
|---|---|
| Save status and score | `POST /sync/add-to-list` (the rating travels with it) |
| Score cleared | also `POST /sync/ratings/remove` |
| Remove | `POST /sync/remove-from-list` |
| Progress, mark one episode | `POST /sync/history`; unmark: `POST /sync/history/remove` for that episode only. Shows map the n-th regular episode through `/tv/episodes/{id}` |
| Check-in | `POST /scrobble/checkin` (never replayed; a 20 s lock; Simkl's "too soon" answer is shown as such) |

The edit sheet writes only on Save: episodes first, then status and score; a half-failed save keeps
what was saved. The quick "+" opens the sheet for a title already listed, else adds it with the
chosen status (one add at a time per title). A refresh started before a write is chained behind it,
so it never marks an old list as fresh.

## 4. Title page

```mermaid
flowchart TD
    open([Title page opens]) --> peek{Kept this session?<br/>30 min}
    peek -- yes --> shown([Shown from memory])
    open --> settings[/users/settings<br/>once per run/]
    settings --> rec[API /kind/id: record]
    rec --> eps[API /kind/episodes/id<br/>not for movies]
    rec -- ids.tmdb --> bundle[meta /tmdb/movie or /tmdb/tv<br/>one call, parsed in an isolate]
    open --> page[simkl.com title page]
    open --> art[meta /art/simkl/id]
    open --> entry[The user's list entry<br/>activities, delta or full]
    page -. comments or memos > 0, Forums in view .-> forums[simkl.com comments/ and memos/]
```

Sections are built on demand, and a section hidden in the settings is never built. All of them read
what the page already loaded, except Forums:

| Section | Data | Source | Fallback |
|---|---|---|---|
| Header (cover, logo, banner, score, rank) | Record, art, TMDB | API, meta `/art`, TMDB bundle | Simkl poster and fanart; Simkl's logo while the cover loads |
| Synopsis, next episode | Record, list entry | API | English text |
| Media | Trailers, videos, where to watch, links | Simkl trailers, TMDB videos and providers (JustWatch), simkl.com links | Simkl trailers |
| Related | Collection, relations, recommendations | TMDB collection (movie), Simkl relations, TMDB recommendations (show) | Next source in that order |
| Seasons | Seasons | TMDB bundle | Hidden |
| Episodes | Episodes | Simkl episodes | Empty |
| Cast, Crew | Credits | TMDB credits or aggregate credits | Simkl's director |
| Reviews | Reviews | simkl.com page + TMDB reviews | Hidden |
| Recommendations | Titles | Simkl + TMDB (not TMDB for anime) | Simkl only |
| Lists | Lists containing the title | TMDB bundle | Hidden |
| Stats, Score stats | Watchers, counters, ratings | simkl.com page, Simkl / IMDb / MAL ratings as Simkl gives them, TMDB votes | Hidden |
| Forums | Comments, memos | simkl.com `comments/` and `memos/` (only when the page counts some) | Hidden |
| Pictures | Images | TMDB | Simkl poster and fanart |
| More info | Details | Record, TMDB, page tags, TMDB keywords | Simkl only |

### On tap

| Tap | Request |
|---|---|
| Show's episode | meta `/tmdb/tv/{id}/season/{n}` → TMDB episode sheet (still, guest stars, crew, mark button) |
| Anime's episode, or one TMDB lacks | Simkl episode sheet: the API's episode at once, then simkl.com `…/episode-{n}/` or `…/season-{s}/episode-{n}/` (other titles, rating, network, reactions), once per episode shown. Specials have no page. The episode's comments load by script on simkl.com and are not available |
| Seasons | TMDB show, reused from the bundle (no request) |
| A season | meta `/tmdb/tv/{id}/season/{n}` |
| Person | meta `/tmdb/person/{id}`; a credit opens its Simkl title through `/search/id` |
| Full cast | None (bundle) |
| All reviews | simkl.com `reviews/` |
| All comments, all memos | None when Forums already loaded them |
| Watch order, graph | See below |

### Request count

Cold open, signed in, list fresh:

| Title | On open | Whole page |
|---|---|---|
| Movie | 4: record, simkl.com page, art, TMDB movie | 4 |
| TV show | 5: the same + episodes | up to 7 (Forums) |
| Anime | 5: the same + episodes (TMDB only when Simkl has its TMDB id) | up to 7 (Forums) |
| Opened again within 30 min | 0 to 1 | same |

Add 1 for `/users/settings` on the first title of the run, and 1 to 3 when the list is stale.
simkl.com pages are spaced one second apart. Pull to refresh asks everything again, Forums included.

### Watch order and graph

```mermaid
flowchart LR
    ask([Watch order]) --> mem{Memory}
    mem -- miss --> disk{Disk, 3 days}
    disk -- miss --> walk[Walk: API /kind/id per title<br/>5 at a time, at most 80 titles]
    walk -- movie or anime film --> coll[TMDB collection<br/>from the bundle]
    walk -- no relations --> fr[Simkl franchises top_items]
    walk -- 429 or error mid-walk --> partial[Partial: shown, never saved,<br/>forgotten after 1 min]
```

The graph reuses Watch order's answers (no second walk). Keys include the title language and the
TMDB language. Collection movies without a Simkl id are matched through `/search/id` before they
show a list badge; an edit from the graph reads the list again and never writes blindly.

## 5. Search, Explore, calendar, profile

| Screen | Requests | Kept |
|---|---|---|
| Search, titles | API `/search/{tv,anime,movie}?q=&extended=full` (debounced 400 ms, up to 3 pages until the filters leave a hit) | Not kept; each search keeps its own results |
| Search, no text | Genre browse: `/anime/genres/…`, `/tv/genres/…`, `/movies/genres/…` (60 per page) | Not kept |
| Search, people | meta `/tmdb/search/person`; trending people row `/tmdb/list/trending_person_week` | TMDB session cache |
| Explore | Trending, best, premieres, soon, airing strips (same sources as the home); genre and format cards use pictures bundled with the app (`assets/images/simkl_explore/`) | 30 min |
| Calendar | CDN calendar of the kind + that list; grouping computed once; the clock ticks only while the page is visible | CDN cache, 1 h |
| Profile | `/users/settings`, the three lists, then one after the other `/users/{id}/stats`, `/users/recently-watched-background/{id}` (the header banner), `/lists/user/{id}` (PRO and VIP only). History and Top rated come from the lists | 30 min per account |

The profile banner is Simkl's (fanart of what the user watches now), as on simkl.com; the app's
banner and frame belong to MAL's profile. Simkl has no user search and no endpoint for another
user's lists: only `/users/{id}/stats` is public, so there are no other users' profiles.

## 6. Caches and sign-out

| Cache | Lifetime | Keys |
|---|---|---|
| Title page (`SimklDetailService`) | 30 min, 144 entries | kind, id; title language for the record; season and number for an episode page |
| Lists (`SimklListService`) | 3 min, then activities decide | account |
| Home and Explore rows (`HomeSectionCache`) | 30 min (3 min for personal rows) | row, kind, title language, day |
| CDN | 30 min (trending), 1 h (calendar) | kind, window |
| TMDB (`SimklTmdbClient`) | Session, capped | path, language |
| Watch order | Memory + disk 3 days | kind, id, title and TMDB languages |
| Profile | 30 min | account |

Signing out revokes the token (V2 session), clears the session, resets the title language and
empties the Watch order memory. The other caches hold only public data; the lists reset themselves
on the next read when the account changes.

## 7. Known limits

- Airing this week and the calendar page have no API fallback when the CDN fails (Airing today has).
- The record is read without `extended=full`.
- `/art/simkl/{id}` is kept per title, not per language.
- The profile's `/users/settings` is a second request beside the title language's.
- The home's pull to refresh clears the whole home row cache, the other trackers' rows included.
- Watch order's disk copy survives sign-out (public data, keyed by title).
