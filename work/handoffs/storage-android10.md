# Handoff — `storage-android10`: Android 10+ MediaStore Downloads, ProcessPhoenix-style RestartActivity, backup/storage fixes, Kotlin JUnit tests

**Kind** unit · **Priority** P1 · **Group** audit · **Model** opus

## Needs done first
- `lint-baseline` (Enable flutter_lints + 4 high-value rules and fix all 156 baseline violations (MERGE FREEZE))
- `queue-sync` (Register all 17 audit units + round10-ui-polish, reconcile work/INDEX.md, patch F-31a..h handoffs, validate waves)

## Owns (may create or edit ONLY these)
- `android/app/src/main/kotlin/com/teen/mywatchlist/MainActivity.kt`
- `android/app/src/main/kotlin/com/teen/mywatchlist/RestartActivity.kt`
- `android/app/src/main/kotlin/com/teen/mywatchlist/MediaStoreHelpers.kt`
- `android/app/src/test/kotlin/com/teen/mywatchlist/MediaStoreHelpersTest.kt`
- `android/app/src/main/AndroidManifest.xml`
- `android/app/build.gradle`
- `lib/utils/app_restart.dart`
- `lib/utils/gallery_saver.dart`
- `lib/utils/file_service.dart`
- `lib/widgets/calendar/calendar_export.dart`
- `lib/screens/settings/backup_settings.dart`
- `lib/screens/settings/storage_settings.dart`
- `lib/services/notifications/notification_service.dart`
- `lib/l10n/units/storage-android10/**`
- `test/units/storage-android10/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Add separate-process `RestartActivity.kt` (`android:process=":restart"`, `exported="false"`, `Theme.Translucent.NoTitleBar`) + `com.teen.mywatchlist/app` `restart` channel on Android; on non-Android display a non-dismissible localized modal dialog (`barrierDismissible: false` + `PopScope(canPop: false)`). Record Android-only process restart in `docs/DECISIONS.md`. Wire `AppRestart.restart(context)` in `backup_settings.dart` and `storage_settings.dart`, calling `NotificationService.instance.cancelAll()` and `Workmanager().cancelAll()` before erase-all restart.
- Extract pure Kotlin `MediaStoreHelpers.kt` + `MediaStoreHelpersTest.kt` (JUnit 4 in `android/app/build.gradle`); add `saveFile` on `com.teen.mywatchlist/gallery` using `MediaStore.Downloads.EXTERNAL_CONTENT_URI` on API >= 29 (legacy `DIRECTORY_DOWNLOADS` on API <= 28); extend `saveImage` + `GallerySaver.saveImageBytes`; route `FileStorage.writeFile` (backups, `.ics`) through `saveFile`.
- Wrap `_importXml` in `try/finally` and defer `progress.dispose` to `dialogFuture.whenComplete`; replace unbounded `Thread` in `MainActivity.kt` with a single-thread `ExecutorService` shut down in `onDestroy()` guarding `!isDestroyed`; add per-entry `try/catch (FileSystemException)` in `_scanTemp`.

## Known bugs to fix in scope
- F-08 [P1]: `Phoenix.rebirth()` leaves stale singletons/BLoCs and races on restore/erase-all (`backup_settings.dart:351`, `storage_settings.dart:340`).
- F-17 [P1]: Android 10+ Scoped Storage failures writing backups/`.ics`/images to `/storage/emulated/0/Download` (`MainActivity.kt:40-101`, `file_service.dart:11-47`, `backup_settings.dart:81`, `calendar_export.dart:87`).
- F-19b [P1]: `_importXml` leaks progress dialog/notifier on exception (`backup_settings.dart:265-287`).
- F-62 [P2]: Unbounded `Thread` creation and unguarded `MethodChannel.Result` replies in `MainActivity.kt:53-61`.
- F-64b [P3]: `_scanTemp` aborts on per-entry `FileSystemException` (`storage_settings.dart:151-166`).

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Dart tests in `test/units/storage-android10/` + Kotlin JUnit 4 `MediaStoreHelpersTest.kt`.
- `MAB_BUILD_APK=1 tools/heavy.sh tools/verify.sh` exits 0 locally (including `./gradlew testDebugUnitTest`).
- PR includes Manual Device/Emulator Checklist for API 29 (`mwl_api29`) and API 33+ (`10591f3e0506`).
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
