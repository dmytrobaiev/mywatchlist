# Handoff — `kitsu-simkl-sync-fixes`: Cross-tracker sync REPEATING/Simkl fixes, Simkl V1 fallback & 429 client, Kitsu UTF-8/retry & UI fixes, SessionScopedCaches

**Kind** unit · **Priority** P1 · **Group** audit · **Model** opus

## Needs done first
- `auth-hardening` (OAuth cold-start dedupe, AniList state/TTL, Keystore crash guard, refresh epoch, SessionScopedCaches, sign-out cleanup)

## Owns (may create or edit ONLY these)
- `lib/widgets/user/sync/sync_entry.dart`
- `lib/widgets/user/sync/tracker_entry_editor.dart`
- `lib/widgets/user/sync/tracker_clients.dart`
- `lib/services/tracker_sync_service.dart`
- `lib/services/api/SimKl/simkl_client.dart`
- `lib/services/api/SimKl/simkl_api.dart`
- `lib/services/api/SimKl/simkl_list_service.dart`
- `lib/pages/Simkl/simkl_explore_page.dart`
- `lib/pages/Simkl/simkl_home_page.dart`
- `lib/widgets/Simkl/simkl_profile_view.dart`
- `lib/widgets/Simkl/simkl_edit_sheet.dart`
- `lib/widgets/Simkl/simkl_home_rows.dart`
- `lib/services/api/Kitsu/kitsu_api.dart`
- `lib/services/api/Kitsu/kitsu_media_detail.dart`
- `lib/pages/Kitsu/kitsu_home_page.dart`
- `lib/pages/Kitsu/kitsu_media_page.dart`
- `lib/pages/Kitsu/kitsu_post_page.dart`
- `lib/widgets/Kitsu/media/kitsu_entry_sheet.dart`
- `lib/widgets/Kitsu/feed/kitsu_feed_list.dart`
- `lib/widgets/Kitsu/kitsu_profile_view.dart`
- `lib/widgets/Kitsu/profile/kitsu_paged_tab.dart`
- `test/units/kitsu-simkl-sync-fixes/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Map AniList `REPEATING` (preserving repeating flag) in `sync_entry.dart`/`tracker_entry_editor.dart` so `TrackerEntryEditor` shows Remove and does not overwrite `REPEATING` to `PLANNING`.
- Scope `KitsuEntryClient._userId`, `SimklEntryClient._items`, and Kitsu/Simkl `HomeSectionCache` keys by username, cap `KitsuMediaDetailService` cache, and register clear callbacks with `SessionScopedCaches.register(AccountType.kitsu / simkl, ...)`.
- Use V1 public `Constants.simklClientId` in `SimklClient.getPublic()`, unify `SimklApi.sessionClient` with `SimklClient.instance`, and in `SimklEntryClient.write` call `/sync/ratings/remove` when `score == 0` and sync episode progress via `/sync/history`.
- Decode `utf8.decode(response.bodyBytes)` with safe casts & 15s timeouts in `KitsuApi`; persist newly created `entry` into `_entry` immediately after `service.add()` in `KitsuEntrySheet._save`.
- Fix F-57b polish items across `AnilistEntryClient`, `TrackerSyncService`, Simkl views/edit sheet, and Kitsu feed/media/post/profile/paged tabs.

## Known bugs to fix in scope
- F-21 [P1]: Cross-tracker sync loses AniList `REPEATING` status and hides Remove (`sync_entry.dart:110-166`, `tracker_entry_editor.dart:122,179`).
- F-22b [P1]: Kitsu/Simkl caches not scoped by username or cleared on sign-out/switch.
- F-27 [P1]: `SimklClient.getPublic()` fails on V2 ID and `SimklApi.sessionClient` splits 429 pacing (`simkl_client.dart:69,159-164`, `simkl_api.dart:18-40`).
- F-28 [P1]: `SimklEntryClient.write` cannot clear ratings (`score == 0`) or sync episode progress (`tracker_clients.dart:481-500`).
- F-29 [P2]: Kitsu UTF-8 mojibake/missing timeouts and `KitsuEntrySheet._save` duplicate creation on retry (`kitsu_api.dart:15-140`, `kitsu_entry_sheet.dart:186-200`).
- F-57b [P2]: Sync score normalization, `deleteTracker()` support check, and Simkl/Kitsu UI lifecycle/pagination bugs.

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Failing-test-first regression tests in `test/units/kitsu-simkl-sync-fixes/` covering AniList `REPEATING`, `SimklClient.getPublic()`, `SimklEntryClient.write`, `KitsuApi` UTF-8, `KitsuEntrySheet` retry, and `SessionScopedCaches`.
- `tools/heavy.sh tools/verify.sh` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
