# Start prompts

One block per unit, pasted unchanged into the builder brief after the filled `tools/briefs/builder.md`.

## gate-fix

```text
Unit gate-fix — Make the merge gate meaningful.
Read work/handoffs/gate-fix.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## auth-refresh

```text
Unit auth-refresh — Token refresh and retry for all trackers.
Read work/handoffs/auth-refresh.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## backend-parsers

```text
Unit backend-parsers — mwl-api: port DAL's missing routes and HTML parsers.
Read work/handoffs/backend-parsers.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## mal-auth-calls

```text
Unit mal-auth-calls — Route every MAL request through the token-refresh path.
Read work/handoffs/mal-auth-calls.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## l10n-pipeline

```text
Unit l10n-pipeline — Restore the localization pipeline (ARB sources, per-unit fragments, working language picker).
Read work/handoffs/l10n-pipeline.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## deps-prefs-contract

```text
Unit deps-prefs-contract — Dependencies, Android permissions and the preferences contract.
Read work/handoffs/deps-prefs-contract.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## app-shell

```text
Unit app-shell — App shell seams: settings hub, sidebar, home shell, startup.
Read work/handoffs/app-shell.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## detail-split

```text
Unit detail-split — Split the 1852-line detail screen into sections with seams.
Read work/handoffs/detail-split.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## shared-kit

```text
Unit shared-kit — Shared UI kit: share builder, app bar menu, select widgets, score reveal, web launcher.
Read work/handoffs/shared-kit.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## perf-foundation

```text
Unit perf-foundation — Fluidity foundation: 120 Hz, image decoding, shimmers, root rebuilds.
Read work/handoffs/perf-foundation.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## accounts-ux

```text
Unit accounts-ux — Redesign the account picker, account switcher and account management.
Read work/handoffs/accounts-ux.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## edit-sheet

```text
Unit edit-sheet — Edit-entry sheet: fix pre-fill, dates, episodes, private notes.
Read work/handoffs/edit-sheet.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## user-list-mal

```text
Unit user-list-mal — MAL user anime/manga list (status tabs, sort/filter, view modes, status cache).
Read work/handoffs/user-list-mal.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## list-cards-dal

```text
Unit list-cards-dal — My List grid display: the same visual as DailyAL's grid (the rest of MWL's My List stays).
Read work/handoffs/list-cards-dal.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## user-profile-mal

```text
Unit user-profile-mal — MAL user profile, stats charts and user pop-up.
Read work/handoffs/user-profile-mal.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## profile-polish

```text
Unit profile-polish — Profile screen: readable themed header, chart colours from status tokens, lighter surfaces, no Jikan wait.
Read work/handoffs/profile-polish.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## profile-tabs

```text
Unit profile-tabs — Profile tabs (Friends, Clubs, History) never hang: timeout + MAL page fallback.
Read work/handoffs/profile-tabs.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## sync-dialog

```text
Unit sync-dialog — Cross-tracker sync: two-way dialog, cancel, lazy load, decimal scores.
Read work/handoffs/sync-dialog.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## detail-header

```text
Unit detail-header — Detail header and actions: share, browser, bookmark, More Info, hide score, custom tabs, countdown.
Read work/handoffs/detail-header.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## detail-related-graph

```text
Unit detail-related-graph — Related: view-all grid with statuses and the relation graph (share as PNG).
Read work/handoffs/detail-related-graph.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## detail-synopsis-media

```text
Unit detail-synopsis-media — Synopsis translation, streaming links, videos fallback.
Read work/handoffs/detail-synopsis-media.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## detail-social

```text
Unit detail-social — Reviews AI summary + share, interest stacks and user updates linking to profiles.
Read work/handoffs/detail-social.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## detail-resilience

```text
Unit detail-resilience — Detail sections: no endless skeletons, MAL fallbacks when Jikan fails, round avatars without box shadows.
Read work/handoffs/detail-resilience.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## detail-more-info

```text
Unit detail-more-info — More-info links: studios, magazines, authors, genres, season, media type.
Read work/handoffs/detail-more-info.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## bookmarks

```text
Unit bookmarks — Bookmarks: store, screen, add/remove.
Read work/handoffs/bookmarks.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## calendar

```text
Unit calendar — Anime calendar, weekly schedule, .ics export, add to device calendar.
Read work/handoffs/calendar.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## explore-seasonal

```text
Unit explore-seasonal — Explore page and seasonal screen.
Read work/handoffs/explore-seasonal.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## search-upgrade

```text
Unit search-upgrade — Search: user results, search by id, autocomplete, searchable filters.
Read work/handoffs/search-upgrade.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## home-wiring

```text
Unit home-wiring — Home: working chips, bookmarks/calendar buttons, maintenance dialog, user-list and forum sections.
Read work/handoffs/home-wiring.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## cards-upgrade

```text
Unit cards-upgrade — Anime cards: quick edit, status badges, score reveal, real airing progress.
Read work/handoffs/cards-upgrade.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## settings-prefs-pages

```text
Unit settings-prefs-pages — Settings pages: user prefs, anime/manga, list prefs.
Read work/handoffs/settings-prefs-pages.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## theme-colors

```text
Unit theme-colors — Theme colours: status bar, coherent accents per theme, colour tokens, contrast.
Read work/handoffs/theme-colors.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## settings-theme-about-backup

```text
Unit settings-theme-about-backup — About, backup & restore, clear storage.
Read work/handoffs/settings-theme-about-backup.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## notifications

```text
Unit notifications — Airing notifications.
Read work/handoffs/notifications.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## dub-info

```text
Unit dub-info — Dub info (MyDubList): icons, languages, settings.
Read work/handoffs/dub-info.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## api-prefs

```text
Unit api-prefs — API layer: NSFW, timezone, Jikan rate limits, MAL maintenance.
Read work/handoffs/api-prefs.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## forum-clubs

```text
Unit forum-clubs — Forum posting, profile links, club members in-app.
Read work/handoffs/forum-clubs.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## featured-characters

```text
Unit featured-characters — Featured tags search, character screen sort/dedupe/bookmark/share.
Read work/handoffs/featured-characters.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-pages

```text
Unit anilist-pages — AniList: home, explore, user list, profile (replace placeholders).
Read work/handoffs/anilist-pages.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## kitsu-pages

```text
Unit kitsu-pages — Kitsu: home, explore, user list, profile (replace placeholders).
Read work/handoffs/kitsu-pages.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## simkl-pages

```text
Unit simkl-pages — Simkl: home, explore, user list, profile (replace placeholders).
Read work/handoffs/simkl-pages.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## versioning-ci

```text
Unit versioning-ci — yyyy.m.n versioning and a release workflow that passes.
Read work/handoffs/versioning-ci.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## l10n-quality

```text
Unit l10n-quality — Final translation pass: French (and Arabic) wording of the base and of every unit.
Read work/handoffs/l10n-quality.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## color-sweep

```text
Unit color-sweep — Colour sweep: hardcoded colours of already-merged screens onto the theme tokens.
Read work/handoffs/color-sweep.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## app-icon

```text
Unit app-icon — Circular adaptive launcher icon like DailyAL.
Read work/handoffs/app-icon.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## search-sources

```text
Unit search-sources — Search: every filter returns data without Jikan (MAL search page fallback, live-verified) + studios directory with logos.
Read work/handoffs/search-sources.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## tracker-followups

```text
Unit tracker-followups — Tracker follow-ups: removed rows disappear, Simkl list categories, notifications for every tracker.
Read work/handoffs/tracker-followups.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## stack-polish

```text
Unit stack-polish — Interest stack page: squeezed covers, localized date, readable tabs (DailyAL layout).
Read work/handoffs/stack-polish.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## splash-screen

```text
Unit splash-screen — Launch splash like DailyAL: MWL logo centred on a dark background.
Read work/handoffs/splash-screen.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## tenrai-client

```text
Unit tenrai-client — Tenrai API client (all endpoints) and automatic Jikan → Tenrai failover.
Read work/handoffs/tenrai-client.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## profile-lists

```text
Unit profile-lists — Other users' anime/manga lists, weekly tab and sidebar shortcuts like DailyAL.
Read work/handoffs/profile-lists.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## explore-weekly

```text
Unit explore-weekly — Weekly anime per season (MAL broadcast weekday) and Random without Jikan.
Read work/handoffs/explore-weekly.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## jikan-leftovers

```text
Unit jikan-leftovers — Videos, user updates and user probe without Jikan.
Read work/handoffs/jikan-leftovers.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## bookmarks-everywhere

```text
Unit bookmarks-everywhere — Bookmarks on forum topics, clubs, articles and stacks.
Read work/handoffs/bookmarks-everywhere.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## home-rows

```text
Unit home-rows — Home rows honour the 30-item slider; OVA/ONA and manhwa/manhua/novel rows.
Read work/handoffs/home-rows.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## launch-update-check

```text
Unit launch-update-check — Check for an app update at launch like DailyAL.
Read work/handoffs/launch-update-check.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## small-fixes

```text
Unit small-fixes — Dead settings switches, dub icon on cards and tiles, report recommendation, backup keys.
Read work/handoffs/small-fixes.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-session

```text
Unit mal-session — Optional MAL website session (WebView login, native cookies, CSRF client) + profile comments.
Read work/handoffs/mal-session.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## kitsu-graphql

```text
Unit kitsu-graphql — kitsu-graphql.
Read work/handoffs/kitsu-graphql.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## kitsu-media-page

```text
Unit kitsu-media-page — kitsu-media-page.
Read work/handoffs/kitsu-media-page.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## kitsu-community

```text
Unit kitsu-community — kitsu-community.
Read work/handoffs/kitsu-community.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## kitsu-profile-plus

```text
Unit kitsu-profile-plus — kitsu-profile-plus.
Read work/handoffs/kitsu-profile-plus.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## kitsu-home-extras

```text
Unit kitsu-home-extras — kitsu-home-extras.
Read work/handoffs/kitsu-home-extras.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## simkl-api-compliance

```text
Unit simkl-api-compliance — simkl-api-compliance.
Read work/handoffs/simkl-api-compliance.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## simkl-auth-v2

```text
Unit simkl-auth-v2 — simkl-auth-v2.
Read work/handoffs/simkl-auth-v2.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## simkl-cdn-feeds

```text
Unit simkl-cdn-feeds — simkl-cdn-feeds.
Read work/handoffs/simkl-cdn-feeds.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## simkl-media-page

```text
Unit simkl-media-page — simkl-media-page.
Read work/handoffs/simkl-media-page.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## simkl-profile-plus

```text
Unit simkl-profile-plus — simkl-profile-plus.
Read work/handoffs/simkl-profile-plus.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## simkl-list-sync

```text
Unit simkl-list-sync — simkl-list-sync.
Read work/handoffs/simkl-list-sync.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-explore

```text
Unit ux-explore — Explore like DailyAL: tonal buttons, arrow headers, no extra search, no captions.
Read work/handoffs/ux-explore.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-search

```text
Unit ux-search — Search home and results like DailyAL; one season picker.
Read work/handoffs/ux-search.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-reviews

```text
Unit ux-reviews — Reviewer tap opens the profile directly; Helpful sort by default.
Read work/handoffs/ux-reviews.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-detail-content

```text
Unit ux-detail-content — Detail content like DailyAL: adaptation tiles, empty featured hidden, fixed cast thumbnails.
Read work/handoffs/ux-detail-content.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-edit-sheet

```text
Unit ux-edit-sheet — Edit sheet as DailyAL's single compact card; sync panel behind More options.
Read work/handoffs/ux-edit-sheet.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-calendar

```text
Unit ux-calendar — Calendar as DailyAL's week grouped by day; never opens on an empty day.
Read work/handoffs/ux-calendar.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-seasonal

```text
Unit ux-seasonal — Seasonal header and list rows like DailyAL.
Read work/handoffs/ux-seasonal.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-theme

```text
Unit ux-theme — Theme settings without captions or preview card.
Read work/handoffs/ux-theme.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-home

```text
Unit ux-home — Home like DailyAL: status badge on cards, plain header icons, Fall row order.
Read work/handoffs/ux-home.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-stack

```text
Unit ux-stack — Interest stack page: MAL title case, collapsing app bar, single-line tabs.
Read work/handoffs/ux-stack.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-forum

```text
Unit ux-forum — Forum topic rows like DailyAL.
Read work/handoffs/ux-forum.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## home-rows-kinds

```text
Unit home-rows-kinds — Home OVA/ONA and manhwa/manhua/novel ranking rows (H3) with tracker cases.
Read work/handoffs/home-rows-kinds.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ux-polish-2

```text
Unit ux-polish-2 — Tonal buttons stay tonal; explicit card hidden with NSFW off like DailyAL.
Read work/handoffs/ux-polish-2.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-notifications

```text
Unit mal-notifications — MAL notifications in the app: notification hub, mark as read, background polling with Android notifications.
Read work/handoffs/mal-notifications.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-messages

```text
Unit mal-messages — MAL private messages: inbox, sent, thread, compose and reply.
Read work/handoffs/mal-messages.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-client-limits

```text
Unit anilist-client-limits — anilist-client-limits.
Read work/handoffs/anilist-client-limits.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-list-fidelity

```text
Unit anilist-list-fidelity — anilist-list-fidelity.
Read work/handoffs/anilist-list-fidelity.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-people-pages

```text
Unit anilist-people-pages — anilist-people-pages.
Read work/handoffs/anilist-people-pages.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-search-filters

```text
Unit anilist-search-filters — anilist-search-filters.
Read work/handoffs/anilist-search-filters.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-social

```text
Unit anilist-social — anilist-social.
Read work/handoffs/anilist-social.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-notifications

```text
Unit anilist-notifications — anilist-notifications.
Read work/handoffs/anilist-notifications.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-settings

```text
Unit anilist-settings — anilist-settings.
Read work/handoffs/anilist-settings.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-media-page

```text
Unit anilist-media-page — anilist-media-page.
Read work/handoffs/anilist-media-page.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-profile-plus

```text
Unit anilist-profile-plus — anilist-profile-plus.
Read work/handoffs/anilist-profile-plus.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-home-extras

```text
Unit anilist-home-extras — anilist-home-extras.
Read work/handoffs/anilist-home-extras.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-episodes

```text
Unit mal-episodes — mal-episodes.
Read work/handoffs/mal-episodes.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-detail-sidebar

```text
Unit mal-detail-sidebar — mal-detail-sidebar.
Read work/handoffs/mal-detail-sidebar.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-seasonal-groups

```text
Unit mal-seasonal-groups — mal-seasonal-groups.
Read work/handoffs/mal-seasonal-groups.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-list-time

```text
Unit mal-list-time — mal-list-time.
Read work/handoffs/mal-list-time.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-profile-extras

```text
Unit mal-profile-extras — mal-profile-extras.
Read work/handoffs/mal-profile-extras.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-list-xml

```text
Unit mal-list-xml — mal-list-xml.
Read work/handoffs/mal-list-xml.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-web-writes-2

```text
Unit mal-web-writes-2 — mal-web-writes-2.
Read work/handoffs/mal-web-writes-2.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-api-small

```text
Unit mal-api-small — mal-api-small.
Read work/handoffs/mal-api-small.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-hub-wiring

```text
Unit mal-hub-wiring — MAL notifications: bell, sidebar entry, background polling when the app is closed, settings switches.
Read work/handoffs/mal-hub-wiring.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-hub-followups

```text
Unit mal-hub-followups — MAL hub follow-ups: in-app thread on message tap, JSON posts through postJson, message poller next to the hub poller.
Read work/handoffs/mal-hub-followups.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## list-time-followups

```text
Unit list-time-followups — My List: time left card field, season/studio/author/rating filters, rewatch badge, time line for every tracker.
Read work/handoffs/list-time-followups.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-ona-ranking

```text
Unit mal-ona-ranking — Top ONA through Jikan/Tenrai (MAL rejects ranking_type=ona); drop the anime_id list sort.
Read work/handoffs/mal-ona-ranking.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## simkl-redesign

```text
Unit simkl-redesign — Simkl screens redesigned from the Simkl UI reference: title page, home, explore/calendar, profile, list rows.
Read work/handoffs/simkl-redesign.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## kitsu-redesign

```text
Unit kitsu-redesign — Kitsu home, explore and library redesigned from the Kitsu UI reference.
Read work/handoffs/kitsu-redesign.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-list-design

```text
Unit anilist-list-design — AniList list and list rows redesigned from the AniList UI reference.
Read work/handoffs/anilist-list-design.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-web-recaptcha

```text
Unit mal-web-recaptcha — MAL writes protected by reCAPTCHA go through an invisible WebView; user pictures in messages.
Read work/handoffs/mal-web-recaptcha.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## simkl-data-plus

```text
Unit simkl-data-plus — Simkl: full CDN fields, next_to_watch_info, external ids, title language, calendar route, check-in.
Read work/handoffs/simkl-data-plus.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## tracker-list-hooks

```text
Unit tracker-list-hooks — Shared My List: adapter hooks for status labels, score display, card badges and a rating prompt.
Read work/handoffs/tracker-list-hooks.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## kitsu-finish

```text
Unit kitsu-finish — Kitsu: follow, groups and library count on profiles, % on every tile, sync editor in the account's rating system.
Read work/handoffs/kitsu-finish.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-polish

```text
Unit anilist-polish — AniList polish: standalone forum page, in-app activities, account title language, settings toggles, image placeholder.
Read work/handoffs/anilist-polish.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## kitsu-polish

```text
Unit kitsu-polish — Kitsu polish: Quick update carousel, exact ratings and reactions in the library, histogram buckets, grid short words, status filter wording.
Read work/handoffs/kitsu-polish.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-polish

```text
Unit mal-polish — MAL polish: Accounts caption, MAL session from its tile, active account after the website login, bell label, Clubs row, Supporter badge for others, time zone in About.
Read work/handoffs/mal-polish.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-polish-2

```text
Unit mal-polish-2 — MAL polish 2: Settings > Accounts uses the new page, Supporter badge for others, time zone in About, dead TrackerTile, cancelled MAL re-login keeps the session.
Read work/handoffs/mal-polish-2.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-polish-2

```text
Unit anilist-polish-2 — AniList polish 2: other users' lists in their score format, exact next airing in list rows, drop ListTimeSummary.of.
Read work/handoffs/anilist-polish-2.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-friends-feed

```text
Unit mal-friends-feed — MAL home: a Friends activity section (friends' latest list updates).
Read work/handoffs/mal-friends-feed.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-pm-composer

```text
Unit mal-pm-composer — MAL messages: WhatsApp-style formatting, photo upload to catbox.moe, BBCode rendering in threads.
Read work/handoffs/mal-pm-composer.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## tracker-contracts

```text
Unit tracker-contracts — Contracts for tracker isolation: tracker-tagged notification payloads, per-tracker preference reads, global notification gate.
Read work/handoffs/tracker-contracts.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## tracker-routes

```text
Unit tracker-routes — Routes and app bar per tracker: calendar, search, bookmarks, bell, sidebar, notification taps, startup page.
Read work/handoffs/tracker-routes.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## anilist-calendar

```text
Unit anilist-calendar — AniList calendar: the weekly airing schedule from AniList.
Read work/handoffs/anilist-calendar.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## kitsu-calendar

```text
Unit kitsu-calendar — Kitsu calendar: upcoming episodes of the user's Kitsu library.
Read work/handoffs/kitsu-calendar.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## simkl-search

```text
Unit simkl-search — Simkl search screen so the search icon opens Simkl's search on Simkl.
Read work/handoffs/simkl-search.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## home-layout-per-tracker

```text
Unit home-layout-per-tracker — Home layout settings per tracker.
Read work/handoffs/home-layout-per-tracker.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## prefs-per-tracker

```text
Unit prefs-per-tracker — Tracker settings per tracker (title language, NSFW, list, cards, detail tabs…).
Read work/handoffs/prefs-per-tracker.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## bookmarks-per-tracker

```text
Unit bookmarks-per-tracker — Bookmarks per tracker.
Read work/handoffs/bookmarks-per-tracker.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## notifications-all-trackers

```text
Unit notifications-all-trackers — Notifications from every connected tracker, one group of switches per tracker.
Read work/handoffs/notifications-all-trackers.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-pm-chat-notifications

```text
Unit mal-pm-chat-notifications — MAL messages: chat-style phone notifications, fast while the app is open.
Read work/handoffs/mal-pm-chat-notifications.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-graph-local

```text
Unit mal-graph-local — MAL relation graph built in the app (no backend needed).
Read work/handoffs/mal-graph-local.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## mal-detail-friends

```text
Unit mal-detail-friends — MAL detail page: friends' scores and statuses (Friends / Top friends / Everyone).
Read work/handoffs/mal-detail-friends.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## data-source-switch

```text
Unit data-source-switch — One data source at a time: probe Jikan at launch, mute it (1 month, configurable) and use Tenrai only.
Read work/handoffs/data-source-switch.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## explore-polish

```text
Unit explore-polish — Explore: DailyAL images on category and genre cards, explicit genres, recommendations/stacks fallbacks, favourites badges.
Read work/handoffs/explore-polish.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## tracker-wiring

```text
Unit tracker-wiring — AniList / Kitsu / Simkl wiring: notifications, profile routes, remove action, MAL-only notes.
Read work/handoffs/tracker-wiring.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## theme-seasons

```text
Unit theme-seasons — Seasonal accents like DailyAL (spring pink, summer deep orange, fall brown, winter light blue).
Read work/handoffs/theme-seasons.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## detail-polish

```text
Unit detail-polish — Detail page polish: News never loads, faster fallbacks, status colours, tabs, numbers.
Read work/handoffs/detail-polish.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## home-fixes

```text
Unit home-fixes — Home: user-list cache per account.
Read work/handoffs/home-fixes.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## backup-fixes

```text
Unit backup-fixes — Backup restore never stops halfway; About closes its HTTP client.
Read work/handoffs/backup-fixes.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## release-fixes

```text
Unit release-fixes — Release: versionCode bump, launcher label, restricted update provider.
Read work/handoffs/release-fixes.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## in-app-update

```text
Unit in-app-update — In-app update: check GitHub releases, download and install APK.
Read work/handoffs/in-app-update.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## deep-links

```text
Unit deep-links — Open myanimelist.net links in the app.
Read work/handoffs/deep-links.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## gate-fix-2

```text
Unit gate-fix-2 — Turn the merge gate green (lockfile, deprecation ratchet, CI gates, stale test, fork-safe updater).
Read work/handoffs/gate-fix-2.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## lint-baseline

```text
Unit lint-baseline — Enable flutter_lints + 4 high-value rules and fix all 156 baseline violations (MERGE FREEZE).
Read work/handoffs/lint-baseline.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## queue-sync

```text
Unit queue-sync — Register all 17 audit units + round10-ui-polish, reconcile work/INDEX.md, patch F-31a..h handoffs, validate waves.
Read work/handoffs/queue-sync.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## auth-hardening

```text
Unit auth-hardening — OAuth cold-start dedupe, AniList state/TTL, Keystore crash guard, refresh epoch, SessionScopedCaches, sign-out cleanup.
Read work/handoffs/auth-hardening.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## rust-security

```text
Unit rust-security — mwl-rust-api: auth constant-time/panic fixes, ImageKit validation, pagination, ApiError, Dockerfile, rust-ci.yml.
Read work/handoffs/rust-security.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## source-routing

```text
Unit source-routing — Enforce single-source routing in TenraiApi._guard, restore Tenrai search filters, fix JikanClient cache/pagination.
Read work/handoffs/source-routing.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## storage-android10

```text
Unit storage-android10 — Android 10+ MediaStore Downloads, ProcessPhoenix-style RestartActivity, backup/storage fixes, Kotlin JUnit tests.
Read work/handoffs/storage-android10.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## ui-lifecycle

```text
Unit ui-lifecycle — Fix UI use-after-dispose crashes, bulk modal lockups, DeferredDisposer, video/forum/BBCode & Round 10 items 3-6,8.
Read work/handoffs/ui-lifecycle.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## round10-ui-polish

```text
Unit round10-ui-polish — Round 10 UI polish: Interest Stacks Mix-style tabs & uncropped covers, Studio grid/score alignment, ClubHtmlWebView.
Read work/handoffs/round10-ui-polish.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
UI directive applies: compare DAL and MWL, keep the better, improve it.
Deliver with the PR procedure of the brief.
```

## ui-links-updater-xml

```text
Unit ui-links-updater-xml — WebLauncher scheme validation, Open in Browser fixes, image_preview MediaStore/leaks, updater & XML importer hardening.
Read work/handoffs/ui-links-updater-xml.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## anilist-bugfixes

```text
Unit anilist-bugfixes — AniList season switch, GraphQL HTTP 200 errors, settings cache invalidation, notification dedup/parsing, SessionScopedCaches.
Read work/handoffs/anilist-bugfixes.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## kitsu-simkl-sync-fixes

```text
Unit kitsu-simkl-sync-fixes — Cross-tracker sync REPEATING/Simkl fixes, Simkl V1 fallback & 429 client, Kitsu UTF-8/retry & UI fixes, SessionScopedCaches.
Read work/handoffs/kitsu-simkl-sync-fixes.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## mal-clients-caches

```text
Unit mal-clients-caches — MAL URL encoding & timeouts, BackupService rollback atomicity, CacheManager/ListStatusCache/RequestsBloc fixes.
Read work/handoffs/mal-clients-caches.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## backend-dart

```text
Unit backend-dart — Harden mwl-api & mwl_commons (crashes, URL validation, cache, 64x retries), add dart test to verify/CI/release.
Read work/handoffs/backend-dart.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## backend-source-routing

```text
Unit backend-source-routing — Align mwl-api & mwl_commons Jikan/Tenrai routing with Tenrai-primary + jikan-edge.
Read work/handoffs/backend-source-routing.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## rust-hardening

```text
Unit rust-hardening — mwl-rust-api: Redis lock/timeout/eviction, bounded BFS graph, LLM JSON resilience, scheduler/CORS, dotenvy.
Read work/handoffs/rust-hardening.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## platform-manifests

```text
Unit platform-manifests — Android manifest deep-link/queries & Gradle fixes (isolated PR with on-device verification).
Read work/handoffs/platform-manifests.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```

## build-hygiene

```text
Unit build-hygiene — Housekeeping: .gitignore, unused root deps, CLAUDE.md, dead restartApp, l10n hardening, changelog.sh, 5 dead files.
Read work/handoffs/build-hygiene.md fully, then the DAL reference files it lists, then the MWL files you own.
Build exactly the Goal, inside the Owns list. Heavy commands only through tools/heavy.sh; never run flutter build or touch the emulator.
Deliver with the PR procedure of the brief.
```
