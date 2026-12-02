# Handoff — `platform-manifests`: Android manifest deep-link/queries & Gradle fixes (isolated PR with on-device verification)

**Kind** unit · **Priority** P2 · **Group** audit · **Model** sonnet

## Needs done first
- `storage-android10` (Android 10+ MediaStore Downloads, ProcessPhoenix-style RestartActivity, backup/storage fixes, Kotlin JUnit tests)

## Owns (may create or edit ONLY these)
- `android/app/src/main/AndroidManifest.xml`
- `android/app/build.gradle`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Set `flutter_deeplinking_enabled="false"` and add `ACTION_VIEW` `https`/`http` `<queries>` for Android 11+ `url_launcher` in `android/app/src/main/AndroidManifest.xml`.
- Fix `rootProject.file(...)` for `storeFile`, migrate `kotlinOptions` -> `compilerOptions`, and remove dead `appAuthRedirectScheme` placeholder in `android/app/build.gradle`.
- Record Android-primary / iOS-deferred platform scope stance in `docs/DECISIONS.md`.

## Known bugs to fix in scope
- F-61 [P2]: Flutter deep-link interception conflict, missing Android 11+ `<queries>` for `url_launcher`, broken relative `storeFile` path, deprecated `kotlinOptions`, dead `appAuthRedirectScheme`.

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- `MAB_BUILD_APK=1 tools/heavy.sh tools/verify.sh` exits 0.
- Mandatory Android 13 (`10591f3e0506`) device verification: MAL deep links via `app_links`, OAuth redirect, and external `url_launcher`.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
