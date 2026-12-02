# Handoff — `backend-dart`: Harden mwl-api & mwl_commons (crashes, URL validation, cache, 64x retries), add dart test to verify/CI/release

**Kind** unit · **Priority** P1 · **Group** audit · **Model** opus

## Needs done first
- `lint-baseline` (Enable flutter_lints + 4 high-value rules and fix all 156 baseline violations (MERGE FREEZE))
- `queue-sync` (Register all 17 audit units + round10-ui-polish, reconcile work/INDEX.md, patch F-31a..h handoffs, validate waves)

## Owns (may create or edit ONLY these)
- `mwl-api/lib/client/http_connect.dart`
- `mwl-api/lib/cache/cache_manager.dart`
- `mwl-api/lib/handlers/handler_core.dart`
- `mwl-api/lib/mwl_local_api.dart`
- `mwl-api/bin/mwl_api.dart`
- `mwl-api/mwl_commons/lib/src/services/html_parser.dart`
- `mwl-api/mwl_commons/lib/src/services/page_parsers.dart`
- `mwl-api/mwl_commons/lib/src/model/html/anime_detailed_html.dart`
- `mwl-api/mwl_commons/lib/src/model/html/user_history.dart`
- `lib/services/api/MAL/mal_connect.dart`
- `mwl-api/pubspec.yaml`
- `mwl-api/test/**`
- `test/units/backend-dart/**`
- `tools/verify.sh`
- `.github/workflows/ci.yml`
- `.github/workflows/release.yml`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Clamp error-body `substring(0, math.min(200, body.length))`, `try/catch` `jsonDecode`, use shared `http.Client`, and stop synchronous UI-isolate re-parse after parser `FormatException` in `http_connect.dart`.
- Fix `html_parser.dart`/`page_parsers.dart`/`anime_detailed_html.dart`/`user_history.dart` crashes (guard `.external_links`, bounds-check `parseGenres` preserving `'Sci-Fi'` & `parseUserHistory`, fix `_getBefore` when `endPattern == null`, fix news/clubs/user-search/stacks/`_toPacific` DST, nullable `trailer`/`resources`, align `UserHistoryList.fromJson`).
- Harden `cache_manager.dart` & `handler_core.dart` (strip `fromCache`/`ttlHours` & canonicalize cache keys, 500-entry LRU + TTL bounds + deep copy + in-flight dedup, `htmlOnly=true` mandatory fields, `['data']` on stacks/recommendations, allowlist/encode URL params, reject `id <= 0`/`page <= 0`, return 404 on unknown routes, reject non-GET verbs in standalone server, sanitize 500 bodies).
- Fix `mal_connect.dart` (catch `http.ClientException`, eliminate 8x8=64x nested in-process retries, propagate real HTTP status codes instead of hardcoding `200`).
- Update `mwl-api/pubspec.yaml` (add `test` dev_dependency, drop unused `intl` & `html_unescape`, keep `retry`), add `mwl-api/test/` unit tests, and wire `(cd mwl-api && dart test)` into `tools/verify.sh`, `.github/workflows/ci.yml`, and `.github/workflows/release.yml`.

## Known bugs to fix in scope
- F-32 [P1]: `RangeError` on short error bodies, unguarded `jsonDecode`, leaked `http.Client`, UI-isolate re-parse (`http_connect.dart`).
- F-33 [P1]: HTML parser & model deserialization crashes (`html_parser.dart`, `page_parsers.dart`, `anime_detailed_html.dart`, `user_history.dart`).
- F-34 [P2]: Cache key poisoning (`fromCache`/`ttlHours`), unbounded cache, shared mutable maps, `htmlOnly` validation bugs (`cache_manager.dart`, `handler_core.dart`).
- F-35 [P1]: Upstream URL param injection, missing `id`/`page` bounds, missing 404 & verb validation, leaked 500 errors (`handler_core.dart`, `bin/mwl_api.dart`).
- F-36 [P2]: 8x8=64x nested retries, uncaught `http.ClientException`, hardcoded 200 status (`mal_connect.dart:44-108`).

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Failing-test-first regression tests in `mwl-api/test/` passing under `(cd mwl-api && dart test)`.
- `tools/heavy.sh tools/verify.sh` exits 0 (including `mwl-api` `dart test`).
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
