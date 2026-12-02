# Handoff — `lint-baseline`: Enable flutter_lints + 4 high-value rules and fix all 156 baseline violations (MERGE FREEZE)

**Kind** foundation · **Priority** P0 · **Group** audit · **Model** opus

## Needs done first
- `gate-fix-2` (Turn the merge gate green (lockfile, deprecation ratchet, CI gates, stale test, fork-safe updater))

## Owns (may create or edit ONLY these)
- `analysis_options.yaml`
- `mwl-api/analysis_options.yaml`
- `tools/deprecation-ratchet.ceiling`
- `lib/**`
- `test/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- MERGE FREEZE on `dev` while this unit is open (only `queue-sync` runs concurrently). Rebase any open branches onto `dev` after merge.
- Add `include: package:flutter_lints/flutter.yaml` plus `avoid_print`, `use_build_context_synchronously`, `cancel_subscriptions`, and `unawaited_futures` to `analysis_options.yaml` (keeping `deprecated_member_use: ignore` guarded by `tools/deprecation-ratchet.ceiling`).
- Commit 1: run `dart fix --apply` for auto-fixable lints and lower `tools/deprecation-ratchet.ceiling` if deprecations dropped.
- Commit 2: resolve remaining manual sites: hand-classify all 51 `unawaited_futures` (benign UI animations/snackbars -> `unawaited(...)`; network/storage futures that can throw -> `.catchError(...)` or `try/catch`; `await` where ordering matters), fix 41 `avoid_print` sites (`if (kDebugMode) debugPrint(...)` or delete sensitive OAuth prints), and guard 6 `use_build_context_synchronously` sites with `mounted`/`context.mounted`.

## Known bugs to fix in scope
- F-37b [P2]: 156 lint violations across `unawaited_futures` (51), `avoid_print` (41 Flutter), `implicit_call_tearoffs` (12), `curly_braces_in_flow_control_structures` (7), `use_build_context_synchronously` (6), `use_super_parameters` (5), `unnecessary_this` (4), `constant_identifier_names` (3), and 27 minor lints.

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- `MAB_CHECK_RATCHET=1 tools/heavy.sh tools/verify.sh` exits 0 with 0 errors, 0 warnings, 0 infos.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
