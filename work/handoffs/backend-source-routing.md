# Handoff — `backend-source-routing`: Align mwl-api & mwl_commons Jikan/Tenrai routing with Tenrai-primary + jikan-edge

**Kind** unit · **Priority** P2 · **Group** audit · **Model** sonnet

## Needs done first
- `backend-dart` (Harden mwl-api & mwl_commons (crashes, URL validation, cache, 64x retries), add dart test to verify/CI/release)
- `source-routing` (Enforce single-source routing in TenraiApi._guard, restore Tenrai search filters, fix JikanClient cache/pagination)

## Owns (may create or edit ONLY these)
- `mwl-api/mwl_commons/lib/src/constants/constant.dart`
- `mwl-api/lib/client/http_connect.dart`
- `mwl-api/test/http_connect_routing_test.dart`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Update `mwl_commons` `Constants.jikanV4` to `https://jikan.lucashdo.com/v1/` (verifying all 32 `lib/` importers of `mwl_commons` remain unaffected).
- Flip `HttpConnect.jikanGetChecked` to Tenrai-primary with `jikan-edge` fallback, add 120 req/min sliding window + `Retry-After` propagation, and add half-open probe guard to `_jikanDownUntil`.

## Known bugs to fix in scope
- none

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Unit tests in `mwl-api/test/http_connect_routing_test.dart` pass.
- `tools/heavy.sh tools/verify.sh` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
