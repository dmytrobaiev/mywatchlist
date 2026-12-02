# Handoff — `ui-links-updater-xml`: WebLauncher scheme validation, Open in Browser fixes, image_preview MediaStore/leaks, updater & XML importer hardening

**Kind** unit · **Priority** P1 · **Group** audit · **Model** opus

## Needs done first
- `storage-android10` (Android 10+ MediaStore Downloads, ProcessPhoenix-style RestartActivity, backup/storage fixes, Kotlin JUnit tests)

## Owns (may create or edit ONLY these)
- `lib/utils/web_launcher.dart`
- `lib/screens/MAL/featured_screen.dart`
- `lib/widgets/common/image_preview.dart`
- `lib/widgets/user/profile/user_pop_sheet.dart`
- `lib/widgets/MAL/review/reviews_list_screen.dart`
- `lib/widgets/MAL/review/review_detail_page.dart`
- `lib/services/updater/update_controller.dart`
- `lib/services/updater/update_dialog.dart`
- `lib/services/list_export/mal_xml_import.dart`
- `test/units/ui-links-updater-xml/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Route `image_preview.dart` `saveImageBytes`/`saveImage` through `GallerySaver.saveImageBytes` (from `storage-android10`) instead of `/storage/emulated/0/Download`.
- Call `openInBrowser` directly on explicit browser buttons in `user_pop_sheet.dart`, `reviews_list_screen.dart`, and `review_detail_page.dart`.
- Restrict `WebLauncher` `confirm: false` strictly to `http`/`https`; route `featured_screen.dart` (including `_SpoilerButton`, collapsed title fallback, and non-anime related taps) and `image_preview.dart` (guard `Uri.tryParse` & local assets) through `openLink`/`openInBrowser`; dispose `PageController`/`StreamListener` in `zoomInImageList` via a `StatefulWidget`.
- Harden `update_controller.dart`/`update_dialog.dart` (set `UpdatePhase.downloading` synchronously before `await _safeAbis()`, re-check `_disposed` after SHA-1, close owned `http.Client`s, validate `https` + GitHub host allowlist) and `mal_xml_import.dart` (50 MB streaming gzip cap, CDATA-safe XML parsing, explicit HTTP status retry filter, `compute` for `existingIds()`).

## Known bugs to fix in scope
- F-17 (image_preview caller) [P1]: Direct writes to `/storage/emulated/0/Download` fail on Android 10+ (`image_preview.dart:126-153`).
- F-48 [P2]: Explicit 'Open in Browser' buttons hijacked by in-app router (`user_pop_sheet.dart:243-246`, `reviews_list_screen.dart:73,93`, `review_detail_page.dart:54-56`).
- F-49, F-53b, F-64c [P2/P3]: Unvalidated non-http schemes with `confirm: false`, unrouted links/spoilers in `featured_screen.dart`, `PageController`/`StreamListener` leaks in `zoomInImageList`.
- F-54 [P2]: Updater double-tap download race, client leaks, unvalidated download host; XML importer gzip bomb & CDATA corruption (`update_controller.dart`, `update_dialog.dart`, `mal_xml_import.dart`).

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Failing-test-first regression tests in `test/units/ui-links-updater-xml/` covering `WebLauncher`, `image_preview`, `UpdateController`, and `MalXmlReader`.
- `tools/heavy.sh tools/verify.sh` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
