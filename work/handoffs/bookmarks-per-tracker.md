# Handoff — `bookmarks-per-tracker`: Bookmarks per tracker

**Kind** unit · **Priority** P0 · **Group** user · **Model** sonnet

## Needs done first
- `tracker-contracts` (Contracts for tracker isolation: tracker-tagged notification payloads, per-tracker preference reads, global notification gate)
- `ui-lifecycle` (Fix UI use-after-dispose crashes, bulk modal lockups, DeferredDisposer, video/forum/BBCode & Round 10 items 3-6,8)
- `anilist-bugfixes` (AniList season switch, GraphQL HTTP 200 errors, settings cache invalidation, notification dedup/parsing, SessionScopedCaches)
- `kitsu-simkl-sync-fixes` (Cross-tracker sync REPEATING/Simkl fixes, Simkl V1 fallback & 429 client, Kitsu UTF-8/retry & UI fixes, SessionScopedCaches)

## Owns (may create or edit ONLY these)
- `lib/screens/bookmarks_screen.dart`
- `lib/widgets/bookmarks/**`
- `lib/cache/bookmarks.dart`
- `lib/pages/Anilist/anilist_media_page.dart`
- `lib/pages/Kitsu/kitsu_media_page.dart`
- `lib/pages/Simkl/simkl_media_page.dart`
- `lib/l10n/units/bookmarks-per-tracker/**`
- `test/units/bookmarks-per-tracker/**`
- `test/units/bookmarks-per-tracker/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Unit U8 of docs/tracker-isolation-audit-2026-10-29.md: the bookmarks screen shows the active tracker's bookmarks only; bookmark buttons on the AniList, Kitsu and Simkl title pages keyed by their own ids; opening a bookmark opens that tracker's own page.
- Owner rule 2026-10-29 (memory tracker-account-isolation, docs/DECISIONS.md): switching the active account is switching app; every screen shows the active tracker's own data; tracker settings are per tracker; notifications come from every connected tracker, each with its own switch. Fakes only in tests; never write to the owner's accounts.

## Known bugs to fix in scope
- F-31f [P1] (`lib/widgets/bookmarks/bookmark_opener.dart:19-81`, `lib/screens/bookmarks_screen.dart:31,98-114`): `BookmarksScreen` mixes all trackers' bookmarks; `openBookmark` hardcodes MAL screens and opens MAL `ForumPostsScreen` with foreign tracker topic IDs. Required fix: Filter `BookmarksScreen` by active tracker, route `openBookmark` to `AnilistMediaPage`/`KitsuMediaPage`/`SimklMediaPage` by `bookmark.tracker`, and guard `forumTopic` by tracker.

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

**UI directive (owner's rule).** MWL's current UI is NOT the reference: the owner wrote it early and calls parts of it badly done. For every screen you touch, read the DAL equivalent's UI code, keep whichever is better (often DAL's), and improve it (hierarchy, spacing, empty/loading/error states, no dead buttons). Stay consistent with the theme system in `lib/user/theme/` (accent color, fonts, dark/black modes). Describe the before/after in the PR body. **Strings:** every screen you own must be fully translatable — move its existing hardcoded literals (e.g. settings_page.dart:55,119, mal_home_page.dart:45-47, mal_home_page_preferences.dart:65) to `S` through your l10n fragment; the checker switches the app to French and flags any English left on your screens. **Colours:** no hardcoded `Colors.*` or `Color(0x…)` in your screens: use `Theme.of(context).colorScheme` and the semantic tokens of lib/widgets/common/app_colors.dart (theme-colors unit, see docs/THEME.md once merged); move the existing hardcoded colours of your files to them. Every text must stay readable on its background (buttons, chips, badges, text on images) in light, dark and black modes.

**Fluidity rules (owner's rule: MWL must feel as smooth as DailyAL).** See `docs/PERFORMANCE.md` once perf-foundation has merged, and `work/inventory/performance.md`.
- Network images only through `AppImage` (decode at displayed size); no `Image.network`.
- Long or unbounded lists: `ListView.builder`/slivers, never a `Column` of many children in a `SingleChildScrollView`; no `shrinkWrap: true` list inside another scroll view; no scroll view per list item.
- No `Opacity`, `BackdropFilter`, `ImageFilter.blur`, `ShaderMask` or blurred `BoxShadow` on repeated items or on whole pages during animations; use alpha colors / FadeTransition.
- No `setState` in scroll listeners; listeners added once and removed in dispose; dispose every controller you create.
- BlocBuilder/Consumer as low in the tree as possible, with `buildWhen`/`BlocSelector`/`context.select`; `const` constructors wherever possible.
- Heavy JSON/HTML parsing off the UI isolate (`Isolate.run`/`compute`); no sync storage reads in `build`; no `print` in hot paths.
- Look at how DAL makes the same screen fluid and do at least as well; the checker compares janky-frame % on a profile build.

## Definition of Done
- Tests: bookmarks isolated per tracker; open goes to the native page.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
