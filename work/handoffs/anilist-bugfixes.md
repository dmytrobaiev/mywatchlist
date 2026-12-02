# Handoff — `anilist-bugfixes`: AniList season switch, GraphQL HTTP 200 errors, settings cache invalidation, notification dedup/parsing, SessionScopedCaches

**Kind** unit · **Priority** P1 · **Group** audit · **Model** opus

## Needs done first
- `auth-hardening` (OAuth cold-start dedupe, AniList state/TTL, Keystore crash guard, refresh epoch, SessionScopedCaches, sign-out cleanup)
- `source-routing` (Enforce single-source routing in TenraiApi._guard, restore Tenrai search filters, fix JikanClient cache/pagination)

## Owns (may create or edit ONLY these)
- `lib/services/api/Anilist/anilist_graphql.dart`
- `lib/services/api/Anilist/anilist_media_detail.dart`
- `lib/services/api/Anilist/anilist_discover_service.dart`
- `lib/services/api/Anilist/anilist_feeds_service.dart`
- `lib/services/api/Anilist/anilist_profile_service.dart`
- `lib/services/api/Anilist/anilist_notifications_service.dart`
- `lib/services/api/Anilist/anilist_list_write.dart`
- `lib/pages/Anilist/anilist_settings_page.dart`
- `lib/pages/Anilist/anilist_notifications_page.dart`
- `lib/pages/Anilist/anilist_media_page.dart`
- `lib/pages/Anilist/anilist_thread_page.dart`
- `lib/pages/Anilist/anilist_activity_page.dart`
- `lib/pages/Anilist/anilist_forum_page.dart`
- `lib/widgets/Anilist/home/anilist_season_screen.dart`
- `lib/widgets/Anilist/settings/notification_types_sheet.dart`
- `lib/widgets/Anilist/social/anilist_social_ui.dart`
- `lib/widgets/Anilist/list/anilist_list_view.dart`
- `lib/widgets/Anilist/profile/profile_social.dart`
- `lib/widgets/Anilist/anilist_home_sections.dart`
- `test/units/anilist-bugfixes/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Key `AnilistMediaDetailService._cache`, `AnilistDiscoverService._rows`, and `HomeSectionCache` `'al:userlist:...'` by user/adult/lang, add LRU caps, and register clear callbacks with `SessionScopedCaches.register(AccountType.anilist, ...)`.
- Invalidate all AniList caches on settings save in `anilist_settings_page.dart` and revert optimistic notification toggles on failure in `notification_types_sheet.dart`.
- Fix `AnilistSeasonScreen` (`connectionState != ConnectionState.done` + `didUpdateWidget` in `_SeasonGridState`), throw on HTTP 200 GraphQL `errors` when requested `data` fields are null, deduplicate paged notifications by `n.id`, and parse `deletedMediaTitles` as `List<dynamic>` joined by `, `.
- Add `mounted` guards (`anilist_social_ui.dart`, `anilist_media_page.dart` + `barHeight >= 200`, `anilist_thread_page.dart`, `anilist_activity_page.dart`, `anilist_forum_page.dart`, `anilist_list_view.dart`), clamp `point10.fromRaw` (`1..4 -> 1`), and enable `AnilistSocialTab` mutual load-more when `_hasNext`.

## Known bugs to fix in scope
- F-22a [P1]: Unbounded/unscoped AniList caches leak across account switches and sign-out.
- F-23 [P2]: AniList settings save leaves stale caches; failed notification toggle stays optimistically flipped.
- F-24 [P1]: `AnilistSeasonScreen` freezes/shows stale grid on season switch (`anilist_season_screen.dart:96-153`).
- F-25 [P2]: `AnilistGraphql` silently caches `[]` on HTTP 200 GraphQL errors (`anilist_graphql.dart:408-412`).
- F-26 [P2]: Duplicate paged notifications and `deletedMediaTitles` list parse crash (`anilist_notifications_page.dart`, `anilist_notifications_service.dart:285`).
- F-57a [P2]: Unmounted `setState`s, `barHeight` crash, `point10.fromRaw` rounding to 0, missing mutual pagination.

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Failing-test-first regression tests in `test/units/anilist-bugfixes/` covering season switch, GraphQL HTTP 200 error, `MediaMergeNotification`, notification dedup, `point10.fromRaw(3) == 1`, and `SessionScopedCaches.clearFor(AccountType.anilist)`.
- `tools/heavy.sh tools/verify.sh` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
