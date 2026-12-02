# Handoff — `mal-clients-caches`: MAL URL encoding & timeouts, BackupService rollback atomicity, CacheManager/ListStatusCache/RequestsBloc fixes

**Kind** unit · **Priority** P1 · **Group** audit · **Model** opus

## Needs done first
- `auth-hardening` (OAuth cold-start dedupe, AniList state/TTL, Keystore crash guard, refresh epoch, SessionScopedCaches, sign-out cleanup)
- `source-routing` (Enforce single-source routing in TenraiApi._guard, restore Tenrai search filters, fix JikanClient cache/pagination)

## Owns (may create or edit ONLY these)
- `lib/services/api/MAL/mal_api.dart`
- `lib/services/api/MAL/scrapper/mal_scrapper.dart`
- `lib/services/api/MAL/web/friends_updates_api.dart`
- `lib/services/api/mwl_api.dart`
- `lib/services/upload/image_upload.dart`
- `lib/cache/cachemanager.dart`
- `lib/user/list_cache/list_status_cache.dart`
- `lib/user/list_cache/list_status_sync.dart`
- `lib/user/requests/requests_bloc.dart`
- `test/units/mal-clients-caches/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Register `ListStatusSync` cooldown reset & `HomeSectionCache.clearPrefix('mal:')` via `SessionScopedCaches.register(AccountType.myanimelist, ...)`.
- Remove `&& bundle.settings.isNotEmpty` gate in `BackupService._write` (`cachemanager.dart:541-569`) so clean-device rollback and empty-settings replace preserve atomicity.
- URL-encode queries/usernames and add 15s timeouts in `mal_api.dart`, `mwl_api.dart`, `mal_scrapper.dart`, and `friends_updates_api.dart`; normalize `MwlApi` trailing slashes without mutating `preferredServers`; stream `MultipartFile.fromFile` + `connectTimeout` + Freeimage host check in `ImageUploader`.
- Await `CacheManager` writes, null-safe `remove`, `try/catch` `jsonDecode`, add `'mydublist - '`, `'mal-user-picture - '`, `'anilist_catalog_v1'` to `dataCachePrefixes`; evict unused `ListStatusCache._watchers` and cancel `_saveTimer`/clear `_dirty` in `clear()`; include owner & `nsfw` in `RequestsBloc.rowCacheKey`.

## Known bugs to fix in scope
- F-22c [P1]: `ListStatusSync` cooldown and MAL `HomeSectionCache` entries leak across sign-out/switch.
- F-30 [P1]: `BackupService._write` skips empty settings rollback on clean device (`cachemanager.dart:541-569`).
- F-55 [P2]: Unencoded MAL/MWL query params/usernames, missing timeouts, `preferredServers` mutation, unstreamed uploads (`mal_api.dart`, `mwl_api.dart`, `mal_scrapper.dart`, `friends_updates_api.dart`, `image_upload.dart`).
- F-56 [P2]: Unawaited `CacheManager` writes, missing cache prefixes, `ListStatusCache` watcher/timer leaks, unscoped `RequestsBloc.rowCacheKey`.

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Failing-test-first regression tests in `test/units/mal-clients-caches/` covering URL encoding, clean-device backup rollback, `ListStatusCache.clear()`, `RequestsBloc.rowCacheKey`, and `SessionScopedCaches`.
- `tools/heavy.sh tools/verify.sh` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
