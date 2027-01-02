import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType, showToast;
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_viewer.dart';
import 'package:mywatchlist/user/Anilist/anilist_quick_add.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_entry_editor.dart';
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// What a title card knows of its AniList title: enough to show it, add it and open the
/// AniList editor on it.
@immutable
class AnilistCardTitle {
  final int id;

  /// `anime` or `manga`.
  final String category;
  final String title;
  final String? coverUrl;

  /// AniList `format` (TV, MOVIE, MANGA…).
  final String? format;

  /// Episodes (anime) or chapters (manga), when known.
  final int? total;

  const AnilistCardTitle({
    required this.id,
    required this.category,
    required this.title,
    this.coverUrl,
    this.format,
    this.total,
  });

  bool get isAnime => category != 'manga';

  /// The shared list row of the title, off the list.
  ListEntryView get view => ListEntryView(
        id: id,
        category: category,
        title: title,
        imageUrl: coverUrl,
        mediaType: anilistMediaType(format),
        total: total ?? 0,
      );
}

/// What the title cards use to read and write the AniList list. The app's singletons by
/// default; tests put an [AnilistCardScope] above the cards.
class AnilistCardEnvironment {
  AnilistCardEnvironment({
    bool Function()? signedIn,
    AnilistGraphql? client,
    AnilistListService? lists,
    AnilistListWrite? write,
    ListStatusCache? cache,
    AnilistViewer? viewer,
    this.editor,
  })  : _signedIn = signedIn,
        _client = client,
        _lists = lists,
        _write = write,
        _cache = cache,
        _viewer = viewer;

  final bool Function()? _signedIn;
  final AnilistGraphql? _client;
  final AnilistListService? _lists;
  final AnilistListWrite? _write;
  final ListStatusCache? _cache;
  final AnilistViewer? _viewer;

  /// Replaces the AniList editor sheet (tests).
  final Future<AnilistEditResult?> Function(
      BuildContext context, ListEntryView entry, AnilistListEntry? detail, AnilistListOptions options)? editor;

  bool get signedIn => _signedIn?.call() ?? UserManager.instance.isAuthenticated(AccountType.anilist);
  AnilistGraphql get client => _client ?? AnilistGraphql.instance;
  AnilistListService get lists => _lists ?? AnilistListService.instance;
  AnilistListWrite get write => _write ?? AnilistListWrite.instance;
  ListStatusCache get cache => _cache ?? ListStatusCache.instance;

  /// The shared `Viewer` read ([AnilistViewer.instance], or one of its own over [client]).
  late final AnilistViewer viewer =
      _viewer ?? (_client == null ? AnilistViewer.instance : AnilistViewer(client: _client, owner: () => null));

  static final AnilistCardEnvironment fallback = AnilistCardEnvironment();
}

/// Puts an [AnilistCardEnvironment] above title cards (tests, or a page with its own services).
class AnilistCardScope extends InheritedWidget {
  const AnilistCardScope({super.key, required this.environment, required super.child});

  final AnilistCardEnvironment environment;

  static AnilistCardEnvironment of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AnilistCardScope>()?.environment ?? AnilistCardEnvironment.fallback;

  @override
  bool updateShouldNotify(AnilistCardScope oldWidget) => !identical(environment, oldWidget.environment);
}

/// The titles with an add or an edit on the way (`category:id`): one at a time per title.
final ValueNotifier<Set<String>> anilistCardBusy = ValueNotifier(const {});

bool _start(String key) {
  if (anilistCardBusy.value.contains(key)) return false;
  anilistCardBusy.value = {...anilistCardBusy.value, key};
  return true;
}

void _end(String key) {
  if (!anilistCardBusy.value.contains(key)) return;
  anilistCardBusy.value = {...anilistCardBusy.value}..remove(key);
}

/// The user's entry of [t] as AniList holds it now (null = not on the list), and the list
/// options when [withOptions]: from the shared [AnilistViewer] when it holds them, else read
/// in the same small request (and kept there for the next callers).
Future<({AnilistListEntry? entry, AnilistListOptions? options})> _readEntry(
    AnilistCardEnvironment env, AnilistCardTitle t, {required bool withOptions}) async {
  final kept = withOptions ? env.viewer.current(maxAge: AnilistViewer.maxAge) : null;
  final askViewer = withOptions && kept == null;
  final data = await env.client.query('''
    query (\$id: Int) {
      Media(id: \$id) { mediaListEntry { ${AnilistListWrite.entryFields} } }
      ${askViewer ? 'Viewer { ${AnilistViewer.selection} }' : ''}
    }
  ''', variables: {'id': t.id}, auth: true);
  final media = data['Media'];
  final raw = media is Map ? media['mediaListEntry'] : null;
  final entry = raw is Map && raw['status'] is String
      ? AnilistListEntry.fromJson(raw, category: t.category, mediaId: t.id, format: t.format)
      : null;
  final viewer = data['Viewer'];
  if (askViewer && viewer is Map<String, dynamic>) env.viewer.put(viewer);
  final options = kept != null
      ? kept.listOptions(isAnime: t.isAnime)
      : viewer is Map && viewer['mediaListOptions'] != null
          ? AnilistListOptions.fromJson(viewer['mediaListOptions'], isAnime: t.isAnime)
          : null;
  return (entry: entry, options: options);
}

/// Keeps what was saved for [t] everywhere: the kept AniList list (Home rows, My List) and
/// the status every card shows.
ListEntryView _remember(AnilistCardEnvironment env, AnilistCardTitle t, AnilistListEntry detail) {
  final base = env.lists.keptEntries(t.category)?.where((e) => e.id == t.id).firstOrNull ?? t.view;
  final view = anilistApplyDetail(base, detail);
  env.lists.put(view, detail: detail);
  AnilistListStatuses.put(view, cache: env.cache);
  return view;
}

void _say(ScaffoldMessengerState? messenger, String message) {
  if (messenger != null && messenger.mounted) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  } else {
    showToast(message).ignore();
  }
}

/// The corner of an AniList title card. A title on the list opens the AniList editor; a title
/// off the list is added at once with the status picked for added titles, or opens the
/// editor, as [AnilistQuickAdd] says. Nothing is written blindly: AniList's own entry of the
/// title is read first (one small request), a title already on the list is only shown with its
/// status. A failed add says so and changes nothing. One action at a time per title.
Future<void> anilistAddOrEdit(BuildContext context, AnilistCardTitle t, {AnilistCardEnvironment? environment}) async {
  final env = environment ?? AnilistCardScope.of(context);
  if (!env.signedIn) return;
  final key = '${t.category}:${t.id}';
  if (!_start(key)) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final cache = env.cache;
  final previous = cache.entryOf(t.id, category: t.category, tracker: AccountType.anilist);
  try {
    final action = previous == null ? await AnilistQuickAdd.load() : AnilistQuickAddAction.openSheet;
    final addNow = previous == null && action == AnilistQuickAddAction.addToList;
    final addStatus = TrackerAddStatus.of(AccountType.anilist, anime: t.isAnime);
    if (addNow) {
      // At once on the card; rolled back below when AniList says otherwise.
      HapticFeedback.lightImpact();
      cache.put(
        t.id,
        CachedListStatus(status: addStatus.malValue(isAnime: t.isAnime)),
        category: t.category,
        tracker: AccountType.anilist,
      );
    }
    final options = env.lists.optionsOf(t.category);
    final read = await _readEntry(env, t, withOptions: options == null && !addNow);
    final current = read.entry;
    if (addNow) {
      if (current != null) {
        // Already on the list (added elsewhere): show it, write nothing.
        _remember(env, t, current);
        return;
      }
      final saved = await env.write.save(AnilistEntryInput(mediaId: t.id, status: anilistStatusValue(addStatus)));
      _remember(env, t, AnilistListEntry.fromJson(saved, category: t.category, mediaId: t.id, format: t.format));
      return;
    }
    if (current != null) {
      _remember(env, t, current);
    } else if (previous != null) {
      // The card knew a status AniList no longer has.
      cache.remove(t.id, category: t.category, tracker: AccountType.anilist);
    }
    if (!context.mounted) return;
    final view = current == null ? t.view : anilistApplyDetail(t.view, current);
    final opts = options ?? read.options ?? const AnilistListOptions();
    // The card is free while the editor is open; the other paths free it in `finally`.
    _end(key);
    final result = env.editor != null
        ? await env.editor!(context, view, current, opts)
        : await showAnilistEntryEditor(context, entry: view, detail: current, options: opts, write: env.write);
    switch (result) {
      case null:
        return;
      case AnilistEditSaved(detail: final detail):
        _remember(env, t, detail);
      case AnilistEditRemoved():
        env.lists.put(view, removed: true);
        cache.remove(t.id, category: t.category, tracker: AccountType.anilist);
    }
  } catch (e) {
    if (previous != null) {
      cache.put(t.id, previous, category: t.category, tracker: AccountType.anilist);
    } else if (cache.entryOf(t.id, category: t.category, tracker: AccountType.anilist) != null) {
      cache.remove(t.id, category: t.category, tracker: AccountType.anilist);
    }
    _say(messenger, anilistWriteError(e));
  } finally {
    _end(key);
  }
}
