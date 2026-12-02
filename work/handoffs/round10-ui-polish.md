# Handoff — `round10-ui-polish`: Round 10 UI polish: Interest Stacks Mix-style tabs & uncropped covers, Studio grid/score alignment, ClubHtmlWebView

**Kind** unit · **Priority** P1 · **Group** audit · **Model** opus

## Needs done first
- `ui-lifecycle` (Fix UI use-after-dispose crashes, bulk modal lockups, DeferredDisposer, video/forum/BBCode & Round 10 items 3-6,8)

## Owns (may create or edit ONLY these)
- `lib/widgets/MAL/content/intereststackwidget.dart`
- `lib/screens/studios/studio_screen.dart`
- `lib/widgets/MAL/home/animecardbar.dart`
- `lib/widgets/forum/club_html_webview.dart`
- `lib/screens/forum/club_screen.dart`
- `lib/widgets/forum/forum_common.dart`
- `test/units/jikan-edge-and-mal-fixes/mal_round10_fixes_test.dart`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Round 10 Item 1 (Interest Stacks placeholder cards & uncropped covers): in `intereststackwidget.dart`, render two stepped theme-adapted Mix-style back tabs (`stepY = 5`, `stepX = 8`, `borderRadius = 10`, `Color.alphaBlend` depth 1 & depth 2 fills with `1.5dp` `scheme.surface` border) when `ordered.length <= depth` while preserving multi-image artwork; adjust `InterestStackCard` cover slot dimensions (`130×198` vertical, `150×224` horizontal) with `BoxFit.contain` over `scheme.surfaceContainerLow` so covers never crop.
- Round 10 Item 2 (Mean score size & grid gap consistency): update `StudioScreen._grid` in `studio_screen.dart` to use `listGridPadding(DisplaySubType.comfortable)` and `listGridGaps(DisplaySubType.comfortable)`; align `AnimeCardBar` in `animecardbar.dart` with `GridCardBar` (`fontSize: 11.5`, star icon `14`, status chip horizontal padding `5`, bar start/end padding `8`/`4`).
- Round 10 Item 7 (Club General tab rendering): add themed auto-sizing `ClubHtmlWebView` in `lib/widgets/forum/club_html_webview.dart` and wire into `ClubScreen._buildGeneral()` (`club_screen.dart`) with `baseUrl: 'https://myanimelist.net/'`, `ColorScheme`-matched CSS, JS `.spoiler` toggling + `ResizeObserver`/image-load height reporting via `JavaScriptChannel`, and navigation interception (`openLink`, `showYouTubeVideo`, `zoomInImage`); polish `MalHtmlBody` in `forum_common.dart` (inline images via `InlineCustomWidget`, linked images navigate, interactive `<div class="spoiler">`, clamped `font-size`).
- Add comprehensive Round 10 unit & widget test suite in `test/units/jikan-edge-and-mal-fixes/mal_round10_fixes_test.dart` covering all 8 Round 10 items.

## Known bugs to fix in scope
- Round 10 Item 1: Similar/MyAnimeList Interest Stack placeholder back layers blend invisibly into surface and `BoxFit.cover` crops posters (`intereststackwidget.dart`).
- Round 10 Item 2: `StudioScreen._grid` hardcoded padding/spacing and `AnimeCardBar` larger font/chip padding cause inconsistent gaps and shrinking mean scores (`studio_screen.dart`, `animecardbar.dart`).
- Round 10 Item 7: `MalHtmlBody` breaks Club General collages/tables, drops `<div class="spoiler">` interactivity and YouTube embeds, and strips `font-size` (`club_screen.dart`, `forum_common.dart`).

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
- `test/units/jikan-edge-and-mal-fixes/mal_round10_fixes_test.dart` passes all 7 verification cases from `implementation_plan_round10.md`.
- `tools/heavy.sh tools/verify.sh` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
