# Handoff — `ui-lifecycle`: Fix UI use-after-dispose crashes, bulk modal lockups, DeferredDisposer, video/forum/BBCode & Round 10 items 3-6,8

**Kind** unit · **Priority** P1 · **Group** audit · **Model** opus

## Needs done first
- `lint-baseline` (Enable flutter_lints + 4 high-value rules and fix all 156 baseline violations (MERGE FREEZE))
- `queue-sync` (Register all 17 audit units + round10-ui-polish, reconcile work/INDEX.md, patch F-31a..h handoffs, validate waves)

## Owns (may create or edit ONLY these)
- `lib/utils/deferred_dispose.dart`
- `lib/widgets/user/list/user_list_view.dart`
- `lib/widgets/user/list/bulk/list_bulk.dart`
- `lib/screens/seasonal/seasonal_screen.dart`
- `lib/screens/user_profile/sections/weekly_section.dart`
- `lib/screens/settings/download_settings.dart`
- `lib/screens/search/search_logic.dart`
- `lib/screens/search/search_filter_panel.dart`
- `lib/screens/MAL/detail/detail_screen.dart`
- `lib/screens/MAL/character_screen.dart`
- `lib/screens/mal_web/mal_chat_screen.dart`
- `lib/screens/mal_web/messages_screen.dart`
- `lib/widgets/user/contenteditwidget.dart`
- `lib/widgets/mal_web/message_composer/composer_controls.dart`
- `lib/widgets/MAL/content/videowidget.dart`
- `lib/widgets/MAL/content/userupdate_widget.dart`
- `lib/widgets/MAL/search/headerwidget.dart`
- `lib/widgets/forum/post_widget.dart`
- `lib/widgets/forum/bbcode_widget.dart`
- `lib/widgets/bookmarks/bookmark_button.dart`
- `lib/constants/constants.dart`
- `lib/l10n/units/ui-lifecycle/**`
- `test/units/ui-lifecycle/**`

Plus `PROJECT-STATE.md` (rewrite in place, within its cap) and `docs/DECISIONS.md` (append one line per decision). Anything else you need is a FINDING to report, never an edit.

## Goal
- Audit lifecycle fixes: guard `_busy.value` with `if (mounted)`; wrap `list_bulk.dart` `work` in `try/finally` + `dialogFuture.whenComplete(progress.dispose)`; introduce shared `DeferredDisposer` in `lib/utils/deferred_dispose.dart` for `search_logic.dart`, `detail_screen.dart`, and `search_filter_panel.dart`; add `mounted`/controller checks (`download_settings.dart`, `mal_chat_screen.dart`, `contenteditwidget.dart`, `composer_controls.dart`, `bookmark_button.dart`); fix `contenteditwidget.dart` `listEquals` tag no-op, serialized inline comment save, and localized `_promptConnectMalWeb`; fix `videowidget.dart` null-safe `song.name`, `controller.close()` in `dispose()`, orientation timer cancel, and fullscreen exit before pop; fix `post_widget.dart` reversed quote jump, `bbcode_widget.dart` `Uri.decodeComponent`/MAL host check/`[yt]`, `messages_screen.dart` `MalWebFormHost`; remove unused `ScrollController` in `headerwidget.dart` and cancel timers in `userupdate_widget.dart`; fix `character_screen.dart` `box.hasSize`, `seasonal_screen.dart` dynamic signed-in actions, and `constants.dart` `alphaDigitExp`.
- Round 10 Item 3 (Media thumbnails): update `nullOrEmpty` in `lib/constants/constants.dart` to handle `String` (`trim().isEmpty`), `Iterable`, and `Map` safely; replace `nullOrEmpty` string checks in `lib/widgets/MAL/content/videowidget.dart` with typed `_hasText(String?)` so promo thumbnails render via `AppImage`.
- Round 10 Item 4 (Video player progress preview alignment): in `videowidget.dart` `_buildBottomSeekBar`, wrap the trailing fullscreen `IconButton` in `Visibility(visible: interactive, maintainSize: true, maintainAnimation: true, maintainState: true, child: IgnorePointer(ignoring: !interactive, child: IconButton(...)))` for exact `0.0px` alignment.
- Round 10 Item 5 (Video player ended state): add `_isEnded => _playerState == PlayerState.ended` in `videowidget.dart`; clear `±10` overlay and keep controls visible on ended; disable double-tap `±10` seeking while `_isEnded`; show centered `Icons.replay_rounded` button (`size: 32`) that seeks to 0, resets `_positionSeconds = 0`, calls `playVideo()`, and schedules auto-hide.
- Round 10 Item 6 (Forum BBCode rendering): upgrade `lib/widgets/forum/bbcode_widget.dart` to convert `\n` to `<br />` outside block tags, support `[left]`, `[justify]`, `[sub]`, `[sup]`, `[img align=left|right]`, and `<div class="spoiler">`, raise `[size=N]` clamp to `50%..200%`, style plain `<blockquote>` via `customStylesBuilder`, allow linked `<img>` inside `<a>` to open link via `onTapUrl` instead of zooming, and render YouTube `<iframe>`/`[yt]` as a clickable preview card opening `showYouTubeVideo`.
- Round 10 Item 8 (Quick Edit Delete button & bottom gesture hint): in `lib/widgets/user/contenteditwidget.dart`, style Delete button (`48×48`, `14px` radius, `scheme.error.withValues(alpha: 0.14)` fill, `scheme.error` `Icons.delete_outline`, `ValueKey('edit-delete')`) placed right of Status (anime bar & manga) or right of Episodes (anime stepper); replace old `_bottomBar()` delete row with centered muted bottom gesture hint (`Edit_Swipe_Hint_Expand`: "Swipe up for more options", `Edit_Swipe_Hint_Collapse`: "Swipe down to collapse") in `lib/l10n/units/ui-lifecycle/`.

## Known bugs to fix in scope
- F-18 [P2]: Unmounted `_busy.value` writes (`user_list_view.dart:285-287`, `seasonal_screen.dart:283-285`, `weekly_section.dart:189-191`).
- F-19a [P1]: Bulk progress modal lockup & notifier disposal race (`list_bulk.dart:364-391`).
- F-20 [P2]: Double-dispose/post-frame disposal races on `TabController`/`ScrollController` (`search_logic.dart`, `detail_screen.dart:253`, `search_filter_panel.dart:150`).
- F-47b, F-50–F-53a, F-64a [P2/P3]: Unmounted context/controller uses, edit-sheet tag/comment/l10n bugs, video player close/orientation/fullscreen bugs, forum quote/BBCode/form host bugs, controller/timer leaks, `box.hasSize` & `alphaDigitExp`.
- Round 10 Items 3, 4, 5, 6, 8: `nullOrEmpty(String?)` breaking video thumbnails & background text, bottom seekbar preview alignment shift, ended-state `±10`/replay UX, BBCode newline/size/align/quote/linked-img/YouTube/spoiler rendering, Quick Edit Delete placement & swipe hint.

## DailyAL reference (read, never copy blindly)
Checkout: `/home/thinkpad/.cache/mwl-mab/dailyal-108` (DAL `upstream/2026.2.6+108`, read-only).
- none

Port the behaviour into MWL's architecture: BLoC for app-wide state, Provider/ChangeNotifier user singletons, MWL's service layer (`lib/services/api/**`), `S` strings via your l10n fragment, multi-tracker awareness (never assume the active account is MAL without checking).

## Inventory
`work/inventory/*.md` lists, per feature, what MWL has and the bugs found on 2026-10-27.

## Definition of Done
- Failing-test-first regression tests in `test/units/ui-lifecycle/` covering quick `+1` unmount, `runBulkWithProgress` exception safety, `DeferredDisposer`, forum quote jump, edit-sheet tag no-op, plus Round 10 Items 3–6 and 8.
- `tools/heavy.sh tools/verify.sh` exits 0.
- `tools/heavy.sh flutter analyze` clean (the gate runs the full `tools/heavy.sh tools/verify.sh`).
- PR against `dev` with `Closes #<issue>`, gate tail, decisions, findings.
