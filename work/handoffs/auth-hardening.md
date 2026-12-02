# Handoff — `auth-hardening`: OAuth cold-start dedupe, AniList state/TTL, Keystore crash guard, refresh epoch, SessionScopedCaches, sign-out cleanup

**Kind** unit · **Priority** P0 · **Group** audit · **Model** opus

## Needs done first
- `lint-baseline` (Enable flutter_lints + 4 high-value rules and fix all 156 baseline violations (MERGE FREEZE))
- `queue-sync` (Register all 17 audit units + round10-ui-polish, reconcile work/INDEX.md, patch F-31a..h handoffs, validate waves)

## Owns (may create or edit ONLY these)
- `lib/main.dart`
- `lib/user/session_scoped_caches.dart`
- `lib/user/base_user.dart`
- `lib/user/user_mal_v2.dart`
- `lib/user/user_manager.dart`
- `lib/user/accounts/account_bloc.dart`
- `lib/user/trackers/provider/tracker_actions.dart`
- `lib/services/auth/anilist_auth_v2.dart`
- `lib/services/auth/mal_auth_v2.dart`
- `lib/services/auth/simkl_auth_v2.dart`
- `lib/services/auth/kitsu_auth.dart`
- `lib/services/auth/auth_webview.dart`
- `lib/services/auth/mal_web_session.dart`
- `lib/services/auth/mal_authresp.dart`
- `lib/services/api/MAL/mal_api.dart`
- `lib/services/api/MAL/web/mal_web_client.dart`
- `lib/services/api/MAL/web/mal_web_store.dart`
- `lib/pages/side_bar.dart`
- `lib/widgets/Kitsu/kitsu_login_dialog.dart`
- `test/units/auth-hardening/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Dedupe OAuth callbacks synchronously at `main.dart` (`_lastHandledOAuthUri` before first `await`) plus per-handler in-flight locks and synchronous `getString`+`remove`; duplicate/missing-verifier callbacks return `false` without touching `AuthStatus`; fix `code.substring(0, 10)` `RangeError` and remove sensitive OAuth logs.
- Wrap `secureStorage.read` + `json.decode` in `try/catch` in `BaseUser.loadFromPreferences()`, deleting corrupted keys and falling back to unauthenticated.
- Verify AniList `state` across all callback paths with 10-min TTL, check `error`, and clear on exchange/cancel/failure; trim `clientId`/`clientSecret` and omit empty `client_secret` in `sendRefreshRequest()`.
- Add monotonic `_sessionEpoch` in `BaseUser` to block session resurrection in `_refresh()` and stale-401 wipes in `sendAuthenticated()`, null-safe `accessToken`, and serialized `flushPersistence()` awaited by WorkManager workers alongside `refreshExpiringTokens()`; load `dotenv` in `malHubCallbackDispatcher` and make `MalApi.clientId` a live getter.
- Add `SessionScopedCaches` (`register`/`clearFor`/`clearAll`) in `lib/user/session_scoped_caches.dart`, invoked by `TrackerActions.signOut` and `AccountBloc` on account switch/removal; route sidebar sign-out through `TrackerActions.signOut`, clear `MalWebSession` + cookies + `MalWebClient.instance.reset()` unconditionally, fix `MalWebStore.load(null)`, and pass `host` context for sidebar Notifications/Messages.
- Harden MAL random `state` + 10-min TTL, `AuthWebView` main-frame exact `Uri` match, `MalWebClient` hop-0 `https` + host check, `MalApi.sessionExpired` sign-out reset, `AppLifecycleListener` resume reset + live-session preservation on cancel + 20s token timeouts, `mal_authresp.dart` null-safe `createdTime`, and `UserManager` listener/init guards. Record `SessionScopedCaches` and custom-scheme OAuth mitigations in `docs/DECISIONS.md`.

## Known bugs to fix in scope
- F-01 [P0]: OAuth cold-start double redemption, `RangeError` on short `code`, release code logging, and duplicate callbacks corrupting `AuthStatus` (`main.dart:216-241`, `mal_auth_v2.dart:120-126,342-371`, `anilist_auth_v2.dart:216-244`, `simkl_auth_v2.dart:152-163`).
- F-02 [P1]: Keystore / corrupted JSON startup crash in `BaseUser.loadFromPreferences()` (`base_user.dart:324-332`, `main.dart:100`).
- F-04 [P1]: AniList OAuth login fixation (no PKCE, lingering/unverified `state` in `anilist_auth_v2.dart:60-68,190-196,216,235-244`).
- F-05 [P1]: Empty `client_secret` sent in `BaseUser.sendRefreshRequest()` (`base_user.dart:150-163`, `user_mal_v2.dart:30-33`).
- F-06 [P1]: Refresh race resurrecting signed-out sessions, stale 401 wipes, nullable `accessToken` deref, unawaited persistence in WorkManager (`base_user.dart`, `user_manager.dart:174`, `main.dart:425-436`).
- F-07 [P1]: Uninitialized `dotenv` in `malHubCallbackDispatcher` and stale static `MalApi.clientId` (`main.dart:374-440`, `mal_api.dart:65`).
- F-09 [P1]: Incomplete sidebar sign-out leaking `MalWebSession`/cookies/`MalWebStore` (`side_bar.dart:128,195-212`, `mal_web_session.dart`, `mal_web_store.dart`, `user_manager.dart:194-206`).
- F-40–F-45, F-47a [P2]: MAL state TTL, `AuthWebView` redirect match, `MalWebClient` hop-0 host check, `MalApi.sessionExpired` reset, Android Custom Tabs cancel/resume handling, `UserManager` listener/init races, sidebar `host` context.

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Failing-test-first regression tests in `test/units/auth-hardening/` covering duplicate callback, short `code`, AniList/MAL state & TTL, `BaseUser` refresh/401/corrupted storage, `MalWebClient` hop-0 foreign host refusal, and `SessionScopedCaches`.
- `tools/heavy.sh tools/verify.sh` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
