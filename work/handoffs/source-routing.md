# Handoff — `source-routing`: Enforce single-source routing in TenraiApi._guard, restore Tenrai search filters, fix JikanClient cache/pagination

**Kind** unit · **Priority** P0 · **Group** audit · **Model** opus

## Needs done first
- `lint-baseline` (Enable flutter_lints + 4 high-value rules and fix all 156 baseline violations (MERGE FREEZE))
- `queue-sync` (Register all 17 audit units + round10-ui-polish, reconcile work/INDEX.md, patch F-31a..h handoffs, validate waves)

## Owns (may create or edit ONLY these)
- `lib/services/api/jikan_source.dart`
- `lib/services/api/Tenrai/tenrai_api.dart`
- `lib/services/api/Tenrai/tenrai_client.dart`
- `lib/services/api/Jikan/jikan_client.dart`
- `lib/services/api/Jikan/jikan_api.dart`
- `lib/services/api/Jikan/jikan_anime_videos.dart`
- `lib/services/api/Jikan/jikan_anime_news.dart`
- `lib/screens/search/search_service.dart`
- `lib/widgets/MAL/review/reviews_feed.dart`
- `test/units/data-source-switch/**`
- `test/units/tenrai-client/**`
- `test/units/source-routing/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Add `_guard(...)` in `TenraiApi` (NOT `TenraiClient`): awaits `source.ready`, throws `TenraiUnavailable` when `source.active != DataSource.tenrai` or `source.tenraiMuted`, calls `source.tenraiFailed()` on network-level errors only (NOT HTTP 5xx for Tenrai-only routes). Catch `SocketException`/`HandshakeException` in `TenraiClient._fetch`. Keep `FeaturedArticles` falling back to `MwlApi` on failure/mute ONLY (never HTTP 200 `data: []`).
- Wire `genresExclude` & `producers` through `JikanApi.getAnimeSearchPaged`/`getMangaSearchPaged` for Tenrai while keeping `UnsupportedError` when `active == DataSource.jikan`.
- Propagate `useCache` into `JikanClient._fromTenrai` -> `source.tenrai.get(tenraiUrl, useCache: useCache)`.
- Fix ONA ranking pagination for Tenrai's 25-item pages, wire ignored `page`/`getProducers` params, and guard `jikanMap(map['jpg'])` in `jikan_anime_videos.dart`/`jikan_anime_news.dart`.
- Append Tenrai-primary entry to `docs/DECISIONS.md` and update `PROJECT-STATE.md` API layer line (keeping <= 80 lines).

## Known bugs to fix in scope
- F-15 [P1]: `TenraiApi` bypasses `JikanSource` active/mute state; `TenraiClient._fetch` misses raw socket/TLS exceptions; `reviews_feed.dart` fallback triggers on empty 200 (`tenrai_api.dart:40-48`, `tenrai_client.dart:119-148`, `reviews_feed.dart:196-216`).
- F-16 [P1]: `genresExclude` and `producers` search filters dropped on Tenrai (`search_service.dart:486-530`, `jikan_api.dart:595-624,764-793`).
- F-46 [P2]: `JikanClient` ignores `useCache: false` on `_fromTenrai` (`jikan_client.dart:87-107,142-167,199-208`).
- F-63 [P3]: ONA ranking 25-item paging, ignored `page`/`getProducers` params, unguarded `map['jpg']` (`jikan_api.dart`, `jikan_anime_videos.dart:197-198`, `jikan_anime_news.dart:56-57`).

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Failing-test-first regression tests covering `TenraiApi` mute/network-error/5xx semantics, `genres_exclude`/`producers` on Tenrai vs `jikan-edge`, and `JikanClient.get(useCache: false)`.
- `tools/heavy.sh tools/verify.sh` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
