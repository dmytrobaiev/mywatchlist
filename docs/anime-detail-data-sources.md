# MAL anime page: data sources and network requests

State of branch `feat/pr557-restore` (PR #557 and its follow-up fixes), December 31, 2026.
This document lists every request the page of an anime makes with a MyAnimeList account, the
section that triggers it, and the fallback used when the first source fails.

## 1. Sources

| Source | Address | What it gives the page |
|---|---|---|
| **MAL API** (official, v2) | `api.myanimelist.net/v2` | Title details (synopsis, header, genres, pictures, recommendations, direct relations, info), your list entry; franchise walk for Watch order and the graph |
| **MAL website** (scraping) | `myanimelist.net`, read by the in-app `mwl-api` | Title page (characters, staff, adaptations, interest stacks, official links, trailer), clubs page, fallback for episodes, statistics, reviews, forum topics and articles |
| **MAL web session** | `myanimelist.net` with your cookies | Your friends' activity (User Updates > Friends) |
| **Tenrai** | `api.tenrai.org/v1` | Primary catalogue source: videos, episodes (titles, dates, synopses), reviews, news, episode forum topics, articles, statistics; fallback for the MAL page |
| **jikan-edge** (third party) | `jikan.lucashdo.com/v1` | Tenrai's fallback once a Tenrai outage is confirmed; the only source for `/userupdates` and non-episode forums |
| **meta.mywatchlist** (our server) | `meta.mywatchlist.goddivor.dev` | `/art`: logos and banner (TMDB, TheTVDB, Cinemeta); `/themes`: openings and endings (AnimeThemes, Deezer and iTunes covers); `/episodes`: episode thumbnails, titles and overviews (TMDB, Cinemeta) |
| **Airing schedule** | `mwl-api` (LiveChart) + AniList GraphQL | Next-episode countdown, the season's streaming links (one request per session, shared with the home page) |

## 2. Requests sent when the page opens

```mermaid
flowchart TD
    open([Page opens]) --> kept{Copy kept<br/>this session?}
    kept -- yes --> entry[MAL API: your list entry only]
    kept -- no --> details[MAL API: title details]
    entry -- entry changed --> details

    open --> page[MAL website: title page]
    page -- success --> pageok[Adaptations · Interest stacks ·<br/>Links · Trailer · first characters and staff]
    page -- no interest stacks --> st1[Tenrai: /stacks]
    open --> cast[Tenrai: /characters + /staff<br/>full cast lists]
    page -- failure --> supp2[Tenrai: /full] & st2[Tenrai: /stacks]

    open --> videos[Tenrai: /videos]
    videos -- failure --> trailer[Trailer from the MAL page]
    open --> art[meta: /art → logos, banner]
    open --> themes[meta: /themes → openings, endings]
    open --> featured[Tenrai: /articles]
    featured -- failure --> featmal[MAL website: articles]
    open --> sched[Schedule: LiveChart season + AniList<br/>countdown, streaming links]
```

## 3. Requests sent when a section comes into view

Sections are built on demand: their request only starts when they come close to the screen. A
section hidden in the settings is never built, so it is never requested.

```mermaid
flowchart LR
    subgraph No_extra_request[No extra request]
      syn[Synopsis] & rel[Related] & rec[Recommendations] & pic[Pictures] & info[More Info]
      cha[Characters] & sta[Staff] & ada[Adaptations] & stk[Interest Stacks] & media[Media]
    end
    syn -. MAL API .-> d((MAL details))
    rel -. MAL API .-> d
    rec -. MAL API .-> d
    pic -. MAL API .-> d
    info -. MAL API .-> d
    cha -. Tenrai .-> c((/characters /staff))
    sta -. Tenrai .-> c
    ada -. scraping .-> p
    stk -. scraping .-> p
    media -. Tenrai .-> v((/videos))

    ep[Episodes] --> te[Tenrai: /episodes] -- failure --> me[MAL website: episode table]
    ep --> mep[meta: /episodes]
    rv[Reviews] --> tr[Tenrai: /reviews] -- failure --> mr[MAL website: reviews] -- failure --> jr[jikan-edge]
    nw[News] --> tn[Tenrai: /news] -- failure --> jn[jikan-edge]
    fo[Forums] --> tf[Tenrai/jikan-edge: /forum] -- slow or failure --> mf[MAL website: title forum]
    cl[Clubs] --> mc[MAL website: /_/clubs]
    uu[User Updates] --> fr[MAL session: friends]
    uu --> ju[jikan-edge: /userupdates]
    ss[Stats + Score Stats] --> ts[Tenrai: /statistics] -- slow or failure --> ms[MAL website: stats page]
```

"Slow or failure" arrows are races: the fallback only starts when the first source has not
answered within 3 seconds (12-second budget overall).

## 4. Section by section

| Section | Data | Request | Fallback |
|---|---|---|---|
| Header (title, score, rank, info) | Details | MAL API (1, on open) | Copy kept this session |
| Header (logo, banner) | Art | meta `/art` (1) | Title poster |
| Status button, edit sheet | Your entry | Part of the details; checked alone when a copy is kept | None |
| Synopsis | Details | None (already loaded) | None |
| Media: videos | Videos | Tenrai `/videos` (1) | Trailer from the MAL page |
| Media: openings, endings | Themes | meta `/themes` (1) | None |
| Media: platforms | Links | MAL page + schedule (already loaded) | None |
| Related | Direct relations | None (MAL details) | Tenrai `/relations` when MAL gives none |
| Adaptations | Adaptations | None (MAL page) | Tenrai `/full` |
| Episodes | List, synopses | Tenrai `/episodes` (1) + meta `/episodes` (1) | MAL website (table) |
| Reviews | Reviews | Tenrai `/reviews` (1) | MAL website, then jikan-edge |
| Recommendations | Recommendations | None (MAL details) | None |
| Interest Stacks | Stacks | None (MAL page) | Tenrai `/stacks` |
| Characters, Staff | Full cast | Tenrai `/characters` + `/staff` (2, on open) | The first ones from the MAL page |
| Forums | Topics | `/forum` (1) | MAL website |
| Clubs | Clubs | MAL website `/_/clubs` (1) | None |
| Pictures | Pictures | None (MAL details) | None |
| News | News | Tenrai `/news` (1) | jikan-edge |
| Featured Articles | Articles | Tenrai `/articles` (1, shared with the page open) | MAL website |
| User Updates | Activity | MAL session (friends) or jikan-edge `/userupdates` (1, depending on the tab) | None |
| Stats, Score Stats | Statistics | Tenrai `/statistics` (1, shared by both sections) | MAL website (stats page) |
| More Info | Info | None (MAL details) | None |

## 5. Request count

Usual case (MAL account, Tenrai and MAL healthy, first time the title is opened):

| When | Requests |
|---|---|
| On open | MAL API details 1 · MAL page 1 · Tenrai `/characters` + `/staff` 2 · Tenrai `/videos` 1 · meta `/art` 1 · meta `/themes` 1 · Tenrai `/articles` 1 · schedule 0 to 2 (once per session) → **8 to 10** |
| Scrolling through the whole page | Episodes 2 · Reviews 1 · Forums 1 · News 1 · Clubs 1 · User Updates 1 · Stats 1 → **8** |
| **Total, whole page** | **16 to 18** |
| Page opened again this session | **1** (your list entry); the rest comes from memory |
| Watch order | MAL API: one request per title of the franchise (5 at a time, kept 3 days) |
| Relation graph after Watch order | **0**: it reuses Watch order's answers |

### Duplicate requests removed while reworking the PR

| Before | Now |
|---|---|
| MAL page **and** Tenrai `/full`, which repeats the page (links, adaptations, producers…) | MAL page; Tenrai `/full` only when the page fails (**−1 request**). Tenrai `/characters` and `/staff` stay: the page only shows about ten characters and four staff |
| Tenrai `/stacks` although the MAL page holds the interest stacks with their covers | Tenrai `/stacks` only when the page has none (**−1**) |
| Tenrai `/relations` although the MAL details already hold every relation | MAL details; Tenrai only when MAL gives none (**−1**) |
| Graph: a second full franchise walk after Watch order | Reuses Watch order's answers (**−N**, N = franchise size) |
| Episode synopsis read from the episode's own page (scraping) | Given by Tenrai with the episode list; the scraping is no longer called |

## 6. Tenrai → jikan-edge switch

```mermaid
flowchart LR
    req[Catalogue request] --> active{Active source}
    active -- Tenrai --> t[Tenrai]
    t -- answer --> ok([Shown])
    t -- error on this request --> j1[jikan-edge for this request only]
    t -- error --> probe{Tenrai probe<br/>/genres/anime}
    probe -- Tenrai answers --> keep[Tenrai stays the source]
    probe -- Tenrai is down --> mute[Tenrai muted:<br/>jikan-edge becomes the source]
    active -- jikan-edge --> j2[jikan-edge]
    j2 -- network failure --> t2[Tenrai, unless muted]
```
