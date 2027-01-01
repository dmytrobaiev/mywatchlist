# Simkl tracker: data sources and rework plan

Plan of December 31, 2026. The Simkl tracker gets the same UI as the MAL tracker (same shell, home,
list, detail page, person page) for movies, TV shows and anime, enriched with TMDB. Simkl pages only use Simkl (API, CDN, simkl.com) and TMDB: never MAL, Jikan, Tenrai or AniList data, even for anime. The Simkl code
stays in its own folders: MAL's UI is copied, never MAL's tracker code (only generic widgets are
shared). The MAL model is [anime-detail-data-sources.md](anime-detail-data-sources.md).

## 1. Sources

| Source | Address | What it gives |
|---|---|---|
| **Simkl API** | `api.simkl.com` | Title details (overview, genres, ratings Simkl / IMDb / MAL, runtime, certification, network, status, budget, revenue, trailers, relations, recommendations), episodes, every external id (TMDB, IMDb, TVDB, MAL, AniList…), the user's lists and all writes (status, score, progress, check-in) |
| **Simkl CDN** | `data.simkl.in` | Trending lists, airing calendar (movies, TV, anime) |
| **simkl.com** (scraping) | `simkl.com/{tv,anime,movies}/{id}` | Watchers distribution, counters, tags, links, studios, reviews, comments, memos |
| **TMDB** through **meta.mywatchlist** | `meta.mywatchlist.goddivor.dev/tmdb/...` (new) | Cast and voice actors, crew, seasons, episode stills, guest stars, pictures (posters, backdrops, logos), videos, keywords, where to watch (JustWatch), release dates and certifications, collections, recommendations, similar titles, TMDB reviews, lists, translations, people (biography, photos, credits). The TMDB key stays on the server |
| **meta.mywatchlist** (existing) | `/art/simkl/:id`, `/episodes/simkl/:id` | Logos and banner, episode thumbnails (TMDB, TVDB, Cinemeta), looked up by the Simkl id |
| **IMDb** | through Simkl | IMDb rating and votes (no free official API; TMDB covers the rest) |

### Finding the TMDB entry

```mermaid
flowchart LR
    s[Simkl title] --> ids{ids.tmdb?}
    ids -- yes --> kind{Simkl kind}
    kind -- movie, or anime of type movie --> m[TMDB movie]
    kind -- TV, or anime TV / ONA / OVA --> t[TMDB TV show]
    ids -- no --> imdb{ids.imdb?}
    imdb -- yes --> find[TMDB /find by IMDb id]
    imdb -- no --> tvdb[TMDB /find by TVDB id]
    t -- anime split in cours --> season[TMDB season from Simkl's TVDB mapping,<br/>then meta's season ranges]
```

## 2. Requests of a title page

```mermaid
flowchart TD
    open([Title page opens]) --> det[Simkl API: details]
    open --> page[simkl.com: title page]
    open --> bundle[meta /tmdb/movie or /tmdb/tv:<br/>one TMDB call with append_to_response]
    open --> art[meta /art: logo, banner]
    bundle -- movie in a collection --> coll[TMDB collection, in the same meta call]
    open -.section in view.-> eps[Simkl episodes + meta season]
    open -.section in view.-> rev[simkl.com reviews, comments, memos]
```

| Page | On open | Whole page |
|---|---|---|
| Movie | 4 | about 7 |
| TV show | 4 | about 9, plus 1 per extra season |
| Anime | 4 | about 9 |
| Person | 1 | 1 |
| Opened again this session | 0 to 1 | 0 to 1 |

## 3. MAL page sections and their Simkl equivalent

| MAL section | Movie | TV show | Anime | Fallback |
|---|---|---|---|---|
| Header, stats | Simkl details + TMDB votes, status, tagline | same | same | Simkl only |
| Logo, banner | meta `/art` | same | same | Simkl fanart |
| Synopsis | Simkl; TMDB translation in the reader's language | same | same | English |
| Media: videos | TMDB videos | same | Simkl trailers + TMDB | Simkl trailers |
| Where to watch | TMDB watch providers (JustWatch credit) | same | same + simkl.com links | simkl.com links |
| Related | TMDB collection | TMDB recommendations (TMDB has no TV relations; Wikidata later) | Simkl relations | TMDB recommendations |
| Seasons | none | TMDB seasons | Simkl entries per cour + TMDB seasons | none |
| Episodes | none | Simkl episodes + TMDB season (stills, guest stars, crew) | same | Simkl only |
| Reviews | simkl.com + TMDB reviews | same | simkl.com | none |
| Recommendations | Simkl + TMDB recommendations, similar | same | Simkl | TMDB |
| Lists (Interest Stacks) | TMDB lists containing the title | same | same | none |
| Characters, cast, voice actors | TMDB credits | TMDB aggregate credits (all roles, episode counts) | TMDB aggregate credits (mostly Japanese voice actors) | none |
| Staff, crew | TMDB crew + Simkl director | TMDB crew, creators | TMDB crew + simkl.com studios | simkl.com |
| Forums | simkl.com comments, memos | same | same | none |
| Pictures | TMDB posters, backdrops, logos | same + season and episode images | same | Simkl poster, fanart |
| Stats, score stats | simkl.com watchers, Simkl / IMDb / TMDB votes | same | same | none |
| More info | Simkl + TMDB companies, languages, release dates, certifications, alternative titles, external ids | same | same + studios, season | Simkl only |
| Clubs, news, user updates | not available | not available | not available | hidden |

## 4. New meta server routes

The key stays on the server; ids are checked (`^\d{1,9}$`) and only these paths exist, so the routes
cannot be used as a general TMDB proxy. Responses are trimmed and cached by the CDN (one day, stale
for seven).

| Route | TMDB call |
|---|---|
| `/tmdb/movie/:id?lang=` | movie + credits, images, videos, keywords, release dates, watch providers, external ids, recommendations, similar, reviews, lists, translations, alternative titles; + the collection when there is one |
| `/tmdb/tv/:id?lang=&season=` | show + aggregate credits, images, videos, keywords, content ratings, watch providers, external ids, recommendations, similar, reviews, lists, translations, alternative titles, episode groups |
| `/tmdb/tv/:id/season/:n?lang=` | season with episodes, guest stars, crew, images |
| `/tmdb/person/:id?lang=` | person + images (photo carousel), combined credits, external ids, translations |

## 5. Rework plan

Each step is its own branch and PR, verified on the emulator before the next one.

| Step | Content | Depends on |
|---|---|---|
| 1. Meta routes | The four `/tmdb/...` routes, tests, deploy | none |
| 2. Shell | MAL-like bottom bar (Home, Search, List, Explore, Profile), MAL-like app bar, no catalogue tabs; one List tab filtered Movies / TV shows / Anime | none |
| 3. Home | MAL-like home with Simkl's own section preferences (today Simkl borrows MAL's): airing calendar, continue watching, trending, premieres, best… | 2 |
| 4. Title page | MAL-like detail screen in `lib/screens/Simkl/detail/`: header (banner, logo, cover card, title switch, stats), synced tabs, every section of the table above | 1 |
| 5. Seasons, episodes | Seasons list, season page, episode sheet (stills, guest stars, crew) | 1, 4 |
| 6. People | Person page with the photo carousel, biography, credits; full cast screen | 1 |
| 7. Related | Movie collections as a watch order, anime relations walk with watch order and graph | 4 |
| 8. Search, Explore | MAL-like search and explore over the three kinds | 2 |
| 9. Profile | MAL-like profile from Simkl's stats and lists | 2 |

Steps 1, 2 and 6 can run in parallel; then 3, 4 and 8; then 5, 7 and 9.
