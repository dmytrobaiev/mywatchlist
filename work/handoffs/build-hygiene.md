# Handoff — `build-hygiene`: Housekeeping: .gitignore, unused root deps, CLAUDE.md, dead restartApp, l10n hardening, changelog.sh, 5 dead files

**Kind** unit · **Priority** P2 · **Group** audit · **Model** sonnet

## Needs done first
- `auth-hardening` (OAuth cold-start dedupe, AniList state/TTL, Keystore crash guard, refresh epoch, SessionScopedCaches, sign-out cleanup)
- `storage-android10` (Android 10+ MediaStore Downloads, ProcessPhoenix-style RestartActivity, backup/storage fixes, Kotlin JUnit tests)
- `ui-lifecycle` (Fix UI use-after-dispose crashes, bulk modal lockups, DeferredDisposer, video/forum/BBCode & Round 10 items 3-6,8)
- `ui-links-updater-xml` (WebLauncher scheme validation, Open in Browser fixes, image_preview MediaStore/leaks, updater & XML importer hardening)
- `anilist-bugfixes` (AniList season switch, GraphQL HTTP 200 errors, settings cache invalidation, notification dedup/parsing, SessionScopedCaches)
- `kitsu-simkl-sync-fixes` (Cross-tracker sync REPEATING/Simkl fixes, Simkl V1 fallback & 429 client, Kitsu UTF-8/retry & UI fixes, SessionScopedCaches)
- `mal-clients-caches` (MAL URL encoding & timeouts, BackupService rollback atomicity, CacheManager/ListStatusCache/RequestsBloc fixes)
- `backend-dart` (Harden mwl-api & mwl_commons (crashes, URL validation, cache, 64x retries), add dart test to verify/CI/release)

## Owns (may create or edit ONLY these)
- `.gitignore`
- `pubspec.yaml`
- `pubspec.lock`
- `CLAUDE.md`
- `lib/main.dart`
- `lib/l10n/units/perf-foundation/intl_fr_FR.arb`
- `tools/l10n/bin/build.dart`
- `tools/l10n/pubspec.yaml`
- `tools/verify.sh`
- `tools/release/changelog.sh`
- `lib/services/api/Anilist/anilist_settings_service.dart`
- `lib/screens/account_switcher_page.dart`
- `lib/pages/settings/optiontile.dart`
- `lib/screens/plainscreen.dart`
- `lib/widgets/Anilist/anilist_media_card.dart`
- `mwl-api/lib/cache/shared_preferences.dart`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Clean `.gitignore:6-8` (remove `*.cc`, `*.swift`, `*.cmake`), remove unused root deps (`awesome_dialog`, `retry`, `shimmer`, `smooth_page_indicator`, `json_annotation`, `build_runner`, `json_serializable`) in `pubspec.yaml` & refresh `pubspec.lock`, and update `CLAUDE.md` (remove `build_runner`, document API 29 emulator AVD `mwl_api29`).
- Add 4 missing `fr_FR` keys to `lib/l10n/units/perf-foundation/intl_fr_FR.arb`; harden `tools/l10n/bin/build.dart` to detect in-file duplicate JSON keys and placeholder mismatches.
- Fix `tools/release/changelog.sh` (`MyWatchList-v${version}-arm64-v8a.apk.sha1` + non-conventional commit fallback) and stale comments in `tools/verify.sh:7` and `tools/l10n/pubspec.yaml:11`.
- Delete ONLY the 5 confirmed unreferenced dead files (`account_switcher_page.dart`, `optiontile.dart`, `plainscreen.dart`, `anilist_media_card.dart`, `mwl-api/lib/cache/shared_preferences.dart`), remove dead `restartApp()` from `lib/main.dart:355-357`, and deduplicate `AnilistScoreFormat` in `anilist_settings_service.dart`.

## Known bugs to fix in scope
- F-66 [P3]: Overbroad `.gitignore` patterns, 7 unused root pubspec dependencies, stale `CLAUDE.md`.
- F-67 [P3]: Missing French keys in `lib/l10n/units/perf-foundation/intl_fr_FR.arb`.
- F-68 [P3]: `tools/l10n/bin/build.dart` misses in-file duplicate JSON keys and placeholder mismatches.
- F-69 [P3]: `tools/release/changelog.sh` wrong APK SHA1 filename and missing non-conventional commit fallback.
- F-70 [P3]: Stale Gradle/comment text in `tools/verify.sh:7` and `tools/l10n/pubspec.yaml:11`.
- F-71 [P3]: 5 confirmed unreferenced dead files, dead `restartApp()` in `lib/main.dart`, duplicate `AnilistScoreFormat`.

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- `MAB_CHECK_RATCHET=1 tools/heavy.sh tools/verify.sh` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
