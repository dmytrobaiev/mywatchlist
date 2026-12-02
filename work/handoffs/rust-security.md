# Handoff — `rust-security`: mwl-rust-api: auth constant-time/panic fixes, ImageKit validation, pagination, ApiError, Dockerfile, rust-ci.yml

**Kind** unit · **Priority** P0 · **Group** audit · **Model** opus

## Needs done first
- `lint-baseline` (Enable flutter_lints + 4 high-value rules and fix all 156 baseline violations (MERGE FREEZE))
- `queue-sync` (Register all 17 audit units + round10-ui-polish, reconcile work/INDEX.md, patch F-31a..h handoffs, validate waves)

## Owns (may create or edit ONLY these)
- `.github/workflows/rust-ci.yml`
- `mwl-rust-api/src/auth.rs`
- `mwl-rust-api/src/config.rs`
- `mwl-rust-api/src/image_service.rs`
- `mwl-rust-api/src/file_storage_service.rs`
- `mwl-rust-api/src/anime_link_service.rs`
- `mwl-rust-api/src/anime_service.rs`
- `mwl-rust-api/src/handlers.rs`
- `mwl-rust-api/src/model.rs`
- `mwl-rust-api/src/model_dto.rs`
- `mwl-rust-api/Cargo.toml`
- `mwl-rust-api/Cargo.lock`
- `mwl-rust-api/Dockerfile`
- `mwl-rust-api/.dockerignore`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Fix Bearer auth parsing (`strip_prefix("Bearer ")`), constant-time equality (`subtle::ConstantTimeEq`), reject empty `BEARER_SECRET`, and redact `Debug` on `Secrets`.
- Validate `image_id` (`^[A-Za-z0-9_-]{1,128}$`) and `image_type == "user-bgs"` (return 400, never `panic!`), use `reqwest` `.query(...)`, verify exact `filePath == expected_path` before `DELETE`, enforce MIME allowlist + magic bytes, and stop caching empty/nonexistent image URLs.
- Fix pagination math (`page.max(1)`, `size.clamp(1, 100)`, saturating multiplication, empty slice on OOB, deterministic sort, paginate `get_all_anime()`, return `Result` instead of `.unwrap()`).
- Introduce typed `ApiError` (`IntoResponse`: 400/502/generic 500 without leaking debug errors) and remove all `.unwrap()`/`panic!()` on request paths.
- Update `Dockerfile` (`FROM rust:1-slim-bookworm AS builder`, `/health` + `HEALTHCHECK`), add `.env.*` to `.dockerignore`, fix all 6 baseline clippy warnings, remove unused `simsearch` & `[profile.dev] opt-level = 3`, and add `.github/workflows/rust-ci.yml` (`Swatinem/rust-cache@v2`, `cargo clippy --all-targets -- -D warnings`, `cargo test`).

## Known bugs to fix in scope
- F-10 [P1]: Auth prefix slice panic, non-constant-time secret comparison, empty `BEARER_SECRET` allowed, `Secrets` debug exposure (`auth.rs:28-34,47`, `config.rs:1-22`).
- F-11 [P1]: ImageKit path traversal/query injection, `panic!` on invalid `image_type`, unverified `DELETE`, missing MIME/magic validation, negative cache pollution (`image_service.rs:24-67`, `file_storage_service.rs:24-125`).
- F-12 [P1]: Broken pagination `min(0, (page - 1) * size)` and `.unwrap()` panics (`anime_link_service.rs:70-72,103-113`).
- F-13 [P1]: Unhandled `.unwrap()`/`panic!()` and debug error leakage in handlers & header parsing (`handlers.rs:22,48,73-106`, `model.rs:98-130`).
- F-14 [P2]: Unpinned Dockerfile base, missing `.env.*` in `.dockerignore`, no `/health`/`HEALTHCHECK`.
- F-65a [P3]: 6 baseline clippy warnings, unused `simsearch`, slow `[profile.dev] opt-level = 3`, missing Rust CI.

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Unit tests in `mwl-rust-api/src/` for auth, `image_id` rejection, pagination, and malformed headers -> 400.
- `(cd mwl-rust-api && cargo clippy --all-targets -- -D warnings && cargo test)` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
