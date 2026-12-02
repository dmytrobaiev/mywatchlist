# Handoff — `gate-fix-2`: Turn the merge gate green (lockfile, deprecation ratchet, CI gates, stale test, fork-safe updater)

**Kind** foundation · **Priority** P0 · **Group** audit · **Model** opus

## Needs done first
- nothing

## Owns (may create or edit ONLY these)
- `.gitignore`
- `pubspec.lock`
- `analysis_options.yaml`
- `mwl-api/analysis_options.yaml`
- `tools/verify.sh`
- `tools/mab.config`
- `tools/deprecation-ratchet.ceiling`
- `tools/check-deprecation-ratchet.sh`
- `.github/workflows/ci.yml`
- `.github/workflows/release.yml`
- `.github/workflows/debug-apk.yml`
- `test/units/data-source-switch/fallbacks_test.dart`
- `lib/services/updater/release_service.dart`
- `linux/flutter/generated_plugins.cmake`
- `macos/Flutter/GeneratedPluginRegistrant.swift`
- `windows/flutter/generated_plugin_registrant.cc`
- `windows/flutter/generated_plugins.cmake`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Lockfile refresh: remove `pubspec.lock` from `.gitignore:62`, refresh tracked `pubspec.lock` via `flutter pub get`, and switch `ci.yml`, `release.yml`, and `debug-apk.yml` to `flutter pub get --enforce-lockfile`.
- Minimal analyzer baseline + ratchet (F-37a): add `analysis_options.yaml` (`analyzer.errors.deprecated_member_use: ignore`) and `mwl-api/analysis_options.yaml` (`avoid_print: false`); add `tools/check-deprecation-ratchet.sh` + `tools/deprecation-ratchet.ceiling`; wire ratchet into `.github/workflows/ci.yml`, `tools/verify.sh` (`MAB_CHECK_RATCHET=1`), and `tools/mab.config` (`VERIFY_ENV_root`).
- Guarded Android Kotlin unit-test hook for `storage-android10` in `tools/verify.sh` (after `flutter build apk --debug`) and `.github/workflows/ci.yml`.
- Unify `ci.yml`, `release.yml`, and `tools/verify.sh` on strict `flutter analyze` (drop `--no-fatal-infos`), add `flutter test --no-pub` and `dart analyze .` (`mwl-api/`) to `release.yml`, drop dead `build_runner`, pass `SIMKL_V2_CLIENT_ID`, and create placeholder `assets/.env` when absent in `tools/verify.sh`.
- Make `updaterRepo` configurable via `const String.fromEnvironment('MWL_UPDATER_REPO', defaultValue: 'goddivor/mywatchlist')` and pass `--dart-define=MWL_UPDATER_REPO=${{ github.repository }}` in `release.yml`; record local/debug default in `docs/DECISIONS.md`.

## Known bugs to fix in scope
- F-03 [Gate-Unblocking]: `test/units/data-source-switch/fallbacks_test.dart:202-210` stale assertion under Tenrai-primary inversion — update to assert `jikan-edge` is hit and Tenrai is not.
- F-37a [P2]: No `analysis_options.yaml` or deprecation ratchet protecting Flutter 3.50 `deprecated_member_use` baseline.
- F-38 [P2]: `--no-fatal-infos` hides analyzer issues; `release.yml` skips tests/`mwl-api` analyze and runs dead `build_runner`; missing `SIMKL_V2_CLIENT_ID`.
- F-39 [P2]: Hardcoded `updaterRepo = 'goddivor/mywatchlist'` breaks fork releases.

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- `MAB_CHECK_RATCHET=1 tools/heavy.sh tools/verify.sh` exits 0 (0 analyzer issues, 3,291/3,291 tests passing, ratchet passes against committed ceiling).
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
