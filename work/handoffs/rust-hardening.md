# Handoff — `rust-hardening`: mwl-rust-api: Redis lock/timeout/eviction, bounded BFS graph, LLM JSON resilience, scheduler/CORS, dotenvy

**Kind** unit · **Priority** P2 · **Group** audit · **Model** opus

## Needs done first
- `rust-security` (mwl-rust-api: auth constant-time/panic fixes, ImageKit validation, pagination, ApiError, Dockerfile, rust-ci.yml)

## Owns (may create or edit ONLY these)
- `mwl-rust-api/src/cache_service.rs`
- `mwl-rust-api/src/anime_service.rs`
- `mwl-rust-api/src/mal_api.rs`
- `mwl-rust-api/src/llm_client.rs`
- `mwl-rust-api/src/model.rs`
- `mwl-rust-api/src/model_dto.rs`
- `mwl-rust-api/src/auth.rs`
- `mwl-rust-api/src/handlers.rs`
- `mwl-rust-api/src/routes.rs`
- `mwl-rust-api/src/main.rs`
- `mwl-rust-api/src/scheduler_service.rs`
- `mwl-rust-api/src/anime_link_service.rs`
- `mwl-rust-api/Cargo.toml`
- `mwl-rust-api/Cargo.lock`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Remove `Mutex` around `redis::aio::MultiplexedConnection` (clone directly + `tokio::time::timeout`), redact Redis password in logs, send `PING` in `check_health()`, bound/evict memory fallback cache, handle `ttl <= 0` & checked `i64` add, and delete dead mismatched `get_link_by_id`/`set_link_by_id`.
- Replace graph traversal with bounded iterative BFS (preserve sibling/back edges, no dangling edges, cap 120 nodes), 24h anime cache TTL, SHA-256 review key; harden LLM JSON (`REVIEW_SYSTEM` example, `response_format: json_object`, strip markdown fences, `#[serde(default)]` on `pros`/`cons`, `Option<String>` content); check `res.status().is_success()` in `MalAPI`, make `Node.main_picture`/`MainPicture.large` `Option`, add `#[serde(other)] Unknown` on `RelationType`, fix numeric `get_year` and `parse_link` trailing slashes.
- Use shared `reqwest::Client` with timeouts, in-process scheduler sync (drop `http://0.0.0.0:{port}/schedules`), retain `JobScheduler` handle, bind `TcpListener` non-blocking, use `RwLock` + `spawn_blocking` + atomic swap on refresh, configurable `ALLOWED_ORIGIN` CORS + custom query headers.
- Replace unmaintained `dotenv` (RUSTSEC-2021-0141) with `dotenvy` and narrow `tokio` features.

## Known bugs to fix in scope
- F-58 [P2]: Redis `Mutex` contention/hangs, credential logging, unbounded memory cache OOM, TTL overflow (`cache_service.rs:12-209`).
- F-59 [P2]: Graph BFS missing sibling/back edges & unbounded growth, LLM JSON parse failures, unverified MAL HTTP status & non-optional serde fields (`anime_service.rs`, `mal_api.rs`, `llm_client.rs`, `model.rs`).
- F-60 [P2]: Missing HTTP timeouts, loopback scheduler call, dropped `JobScheduler`, blocking Tokio work, open CORS (`routes.rs`, `main.rs`, `scheduler_service.rs`, `anime_link_service.rs`).
- F-65b [P3]: Unmaintained `dotenv` crate (RUSTSEC-2021-0141) and overly broad `tokio` features (`Cargo.toml:8,13`).

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Unit tests in `mwl-rust-api/src/` for graph BFS, numeric `get_year`, fenced/optional `ReviewResponse`, `RelationType::Unknown`, and memory cache eviction cap.
- `(cd mwl-rust-api && cargo clippy --all-targets -- -D warnings && cargo test)` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
