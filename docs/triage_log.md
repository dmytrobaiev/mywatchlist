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

## [TRIAGE-002] Fix mwl-rust-api Bearer auth panic, search pagination, and CORS config
- **Date:** 2027-01-02
- **Commit:** `[TRIAGE-002] fix(rust-api): guard Bearer prefix, fix search pagination, configure CORS origins`
- **Issue:** `mwl-rust-api/src/auth.rs:30` sliced `token[7..]` on any header starting with `"Bearer"`, panicking on `"Bearer"`/`"Bearer "`; `mwl-rust-api/src/anime_link_service.rs:104,110` unwrapped `anime_query.query` and computed `min(0, (page - 1) * size)` (always `0`, breaking pagination and underflowing on `page == 0`); `mwl-rust-api/src/routes.rs:84` hardcoded `http://localhost:3000` for CORS.
- **Reason:** Eliminate remotely triggerable request panics in auth/search, make page > 1 search pagination work deterministically, and allow production deployments to configure CORS origins via `ALLOWED_ORIGINS`.
- **Change:** Replaced `token[7..]` with `extract_bearer_token` using `strip_prefix("Bearer ")`, added deterministic score+id sorting and `paginate_links` with `saturating_sub`/`saturating_mul` and safe `None` query handling, replaced hardcoded CORS origin with `parse_allowed_origins` reading `ALLOWED_ORIGINS` (defaulting to `http://localhost:3000`), and added unit tests in all three modules.
- **Files touched:**
  - `mwl-rust-api/src/auth.rs`
  - `mwl-rust-api/src/anime_link_service.rs`
  - `mwl-rust-api/src/routes.rs`
  - `docs/triage_log.md`
- **Depends on:** `TRIAGE-001`

## [TRIAGE-003] Deduplicate main.dart userManager.addListener MAL sync callbacks
- **Date:** 2027-01-02
- **Commit:** `[TRIAGE-003] fix(startup): deduplicate userManager MAL sync listeners`
- **Issue:** `lib/main.dart:178,183` registered two separate `userManager.addListener` callbacks that unconditionally invoked `MalWebStore.instance.load` and `ListStatusSync.instance.syncIfDue` on every `UserManager` notification—including unrelated AniList, Kitsu, Simkl, or token-refresh updates.
- **Reason:** Avoid redundant disk/network sync triggers and duplicate listener registrations during startup and multi-tracker account activity.
- **Change:** Extracted `MalAccountSyncListener` in `lib/services/startup/mal_account_sync_listener.dart` tracking `(malAuthenticated, normalizedUsername)` transitions, replaced the two `userManager.addListener` calls in `lib/main.dart` with a single attached listener, and added unit tests in `test/units/startup/mal_account_sync_listener_test.dart`.
- **Files touched:**
  - `lib/services/startup/mal_account_sync_listener.dart`
  - `lib/main.dart`
  - `test/units/startup/mal_account_sync_listener_test.dart`
  - `docs/triage_log.md`
- **Depends on:** `TRIAGE-001`
