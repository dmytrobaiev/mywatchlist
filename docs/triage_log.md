# `:triage` Playground Change Log

This log records **before and after** state for every committed change on the `triage` playground branch. Intermediate debugging, CI retries, and squashed fixups are never logged here.

---

## [TRIAGE-001] Bootstrap triage CI, release workflow sync, logbook, and guard tests
- **Date:** 2027-01-02
- **Commit:** `[TRIAGE-001] ci(triage): bootstrap triage CI, sync release workflow, logbook, and guards`
- **Issue:** The `triage` branch had no push-triggered GitHub Actions verification workflow (`.github/workflows/release.yml` only triggered on `20*` release tags and pinned older action versions `checkout@v4`, `setup-java@v4`, `upload-artifact@v4`, and `flutter-version: 3.50.4`), no structured change logbook, and no automated guard tests to prevent architectural regressions.
- **Reason:** Repository policy requires verifying exclusively via GitHub Actions (zero local tests/analyze/builds), building arm64 APKs for manual testing on `triage`, and monitoring every playground change with explicit dependency and touched-file tracking.
- **Change:** Synced `.github/workflows/release.yml` with `dev`'s action versions (`checkout@v7`, `setup-java@v6`, `upload-artifact@v7`, `channel: 'stable'`, `bash tools/l10n/build.sh`), added `.github/workflows/triage-ci.yml` adapted from `dev`'s `ci.yml`/`debug-apk.yml` and `dev-old`'s `rust-ci.yml` (running Flutter analyze, `test/triage_guards/`, full `flutter test`, `mwl-api` analyze/test, `mwl-rust-api` `cargo test`, and Release arm64-v8a APK upload), initialized `docs/triage_log.md`, and added isolated guard tests under `test/triage_guards/triage_arch_guards_test.dart`.
- **Files touched:**
  - `.github/workflows/release.yml`
  - `.github/workflows/triage-ci.yml`
  - `docs/triage_log.md`
  - `test/triage_guards/triage_arch_guards_test.dart`
- **Depends on:** `None`
