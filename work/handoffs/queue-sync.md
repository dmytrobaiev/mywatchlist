# Handoff — `queue-sync`: Register all 17 audit units + round10-ui-polish, reconcile work/INDEX.md, patch F-31a..h handoffs, validate waves

**Kind** foundation · **Priority** P0 · **Group** audit · **Model** sonnet

## Needs done first
- `gate-fix-2` (Turn the merge gate green (lockfile, deprecation ratchet, CI gates, stale test, fork-safe updater))

## Owns (may create or edit ONLY these)
- `work/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Reconcile `work/INDEX.md` Status column against `dev` by verifying all `⬜ todo` rows (`mal-friends-feed`, `l10n-quality`, and the 9 tracker-isolation units) and marking `gate-fix-2` as `✅ done`.
- Register all 17 codebase audit units plus `round10-ui-polish` in `work/_generate-units.mjs`, fold Round 10 items 3/4/5/6/8 into `ui-lifecycle`, and patch the tracker-isolation units with verified `F-31a`–`F-31h` bugs and audit `needs`.
- Run `node work/_generate-units.mjs`, `node tools/mab/plan-waves.mjs --component root`, and dry-run `tools/mab/owns-check.mjs` across all 18 new units to confirm zero unreachable/cyclic units and zero owned-file overlaps within any wave.

## Known bugs to fix in scope
- none

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- `node tools/mab/plan-waves.mjs --component root` reports zero unreachable/cyclic units and zero overlaps across waves.
- `owns-check.mjs` passes for every new unit.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
