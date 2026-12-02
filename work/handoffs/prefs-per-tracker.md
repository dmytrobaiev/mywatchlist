# Handoff — `prefs-per-tracker`: Tracker settings per tracker (title language, NSFW, list, cards, detail tabs…)

**Kind** unit · **Priority** P0 · **Group** user · **Model** opus

## Needs done first
- `tracker-contracts` (Contracts for tracker isolation: tracker-tagged notification payloads, per-tracker preference reads, global notification gate)
- `home-layout-per-tracker` (Home layout settings per tracker)
- `auth-hardening` (OAuth cold-start dedupe, AniList state/TTL, Keystore crash guard, refresh epoch, SessionScopedCaches, sign-out cleanup)

## Owns (may create or edit ONLY these)
- `lib/user/preferences/**`
- `lib/screens/settings/user_prefs_settings.dart`
- `lib/screens/settings/list_prefs_settings.dart`
- `lib/screens/settings/anime_manga_settings.dart`
- `lib/screens/settings/dub_settings.dart`
- `lib/screens/settings/prefs/**`
- `lib/widgets/user/list/card_layout_editor.dart`
- `lib/screens/settings/settings_page.dart`
- `lib/l10n/units/prefs-per-tracker/**`
- `test/units/prefs-per-tracker/**`
- `test/units/prefs-per-tracker/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Unit U5 of docs/tracker-isolation-audit-2026-10-29.md (section B): split general/content/list preference groups into app scope vs tracker scope (use TrackerScope from tracker-contracts), per-tracker storage with a one-time migration, PreferencesBloc swaps the tracker scope when the active account changes (readers unchanged), tracker-scoped settings pages say which tracker they edit. Exclude notification_preferences.dart (notifications-all-trackers owns it).
- Owner rule 2026-10-29 (memory tracker-account-isolation, docs/DECISIONS.md): switching the active account is switching app; every screen shows the active tracker's own data; tracker settings are per tracker; notifications come from every connected tracker, each with its own switch. Fakes only in tests; never write to the owner's accounts.

## Known bugs to fix in scope
- F-31d [P1] (`lib/user/preferences/preferences_bloc.dart:17-35`, `tracker_scope.dart:31-154`): Frozen `TrackerScope` (`readFor`/`writeFor`) has 0 callers; `PreferencesBloc` shares one global blob across all 4 trackers (leaking `nsfw`, `preferredTitle`, `startupPage`, default tabs, detail settings). Required fix: Wire `TrackerScope` into `PreferencesBloc` following `UserManager.instance.currentTracker` and pass explicit tracker in background workers (`readFor(tracker)`).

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
- Tests: a tracker setting changed on AniList leaves MAL's; migration keeps current values for every tracker; app-scope settings stay global.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
