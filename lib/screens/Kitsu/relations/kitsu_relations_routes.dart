import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/screens/Kitsu/relations/kitsu_relation_graph_screen.dart';
import 'package:mywatchlist/screens/Kitsu/relations/kitsu_watch_order_screen.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart' show KitsuLibrary;
import 'package:mywatchlist/services/api/Kitsu/kitsu_my_library.dart' show KitsuMyEntry;
import 'package:mywatchlist/services/api/Kitsu/kitsu_relations_service.dart';
import 'package:mywatchlist/user/Kitsu/kitsu_list_statuses.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_entry_sheet.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Opens the watch order of the Kitsu title [mediaId] (`kind` is `anime` or `manga`, [title] in
/// the app bar while it loads); [graph] opens its relation graph instead. Both are drawn from
/// one walk of the franchise (`KitsuRelationsService`): opening the other one afterwards asks
/// nothing.
Future<void> openKitsuWatchOrder(
  BuildContext context, {
  required String mediaId,
  required String kind,
  required String title,
  bool graph = false,
  KitsuRelationsLinks links = const KitsuRelationsLinks(),
}) {
  final relationKind = KitsuRelationKind.of(kind);
  final uid = kitsuRelationUid(relationKind, mediaId);
  if (uid == null) {
    // Not a Kitsu id (a slug): the title page, which knows the title.
    return openKitsuTitle(context, kind: relationKind.media, id: mediaId, title: title);
  }
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => graph
        ? KitsuRelationGraphScreen(mediaId: uid, title: title, links: links)
        : KitsuWatchOrderScreen(
            mediaId: uid, title: title, links: links, manga: relationKind == KitsuRelationKind.manga),
  ));
}

/// Opens the relation graph of the Kitsu title [mediaId] (a [kitsuRelationUid]). [statuses]
/// are the user's library entries the caller already read.
Future<void> openKitsuRelationGraph(
  BuildContext context, {
  required int mediaId,
  String? title,
  KitsuRelationStatuses? statuses,
  KitsuRelationsLinks links = const KitsuRelationsLinks(),
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => KitsuRelationGraphScreen(
        mediaId: mediaId,
        title: title,
        statuses: statuses,
        links: links,
      ),
    ));

/// What a library edit of a franchise title changed: the entry saved, or null when removed.
@immutable
class KitsuRelationEdit {
  final KitsuRelationEntry entry;
  final ListEntryView? saved;

  const KitsuRelationEdit(this.entry, this.saved);
}

/// The user's Kitsu library entries of the franchise's titles, by media type and Kitsu id.
@immutable
class KitsuRelationStatuses {
  final Map<KitsuRelationKind, Map<String, ListEntryView>> byKind;

  const KitsuRelationStatuses(this.byKind);

  static const KitsuRelationStatuses empty = KitsuRelationStatuses({});

  ListEntryView? of(KitsuRelationEntry entry) => byKind[entry.kind]?[entry.mediaId];

  /// The statuses once [edit] is applied.
  KitsuRelationStatuses withResult(KitsuRelationEdit edit) {
    final list = {...?byKind[edit.entry.kind]};
    if (edit.saved == null) {
      list.remove(edit.entry.mediaId);
    } else {
      list[edit.entry.mediaId] = edit.saved!;
    }
    return KitsuRelationStatuses({...byKind, edit.entry.kind: list});
  }
}

/// Reads the library entries of [ids] (franchise ids, [kitsuRelationUid]) in one request:
/// the entry of each title in the library (a title missing from the answer is not in it).
typedef KitsuRelationsLibraryRead = Future<Map<int, KitsuMyEntry>> Function(List<int> ids);

/// Opens the Kitsu edit sheet of a title. Pops what was saved.
typedef KitsuRelationsEditor = Future<KitsuEntryResult?> Function(
  BuildContext context,
  KitsuRelationEntry entry,
);

/// How the watch order and the graph reach the rest of the app: the franchise service, the
/// user's library statuses, opening and editing a title. Tests pass fakes.
class KitsuRelationsLinks {
  final KitsuRelationsService? _service;
  final bool Function()? _signedIn;
  final ListStatusCache? _cache;
  final KitsuRelationsLibraryRead? _library;
  final KitsuRelationsEditor? _editor;

  /// Opens a title (tests); the Kitsu title page by default.
  final void Function(BuildContext context, KitsuRelationEntry entry)? onOpen;

  const KitsuRelationsLinks({
    KitsuRelationsService? service,
    bool Function()? signedIn,
    ListStatusCache? cache,
    KitsuRelationsLibraryRead? library,
    KitsuRelationsEditor? editor,
    this.onOpen,
  })  : _service = service,
        _signedIn = signedIn,
        _cache = cache,
        _library = library,
        _editor = editor;

  KitsuRelationsService get service => _service ?? KitsuRelationsService.instance;
  ListStatusCache get cache => _cache ?? ListStatusCache.instance;

  /// The edit sheet is offered (a Kitsu session).
  bool get canEdit => (_signedIn ?? _hasSession)();

  static bool _hasSession() => UserManager.instance.isAuthenticated(AccountType.kitsu);

  /// Titles whose library entry was asked this session (in the library or not): the list
  /// status cache follows their edits from then on, so they are not asked again.
  static final Set<String> _checked = {};

  /// Titles asked per request.
  static const int _perRequest = 50;

  /// The user's library entry of every title of [graph]: the list status cache (Kitsu's,
  /// fed by every library read and every edit, no request) first. The titles it does not
  /// know, and that were not asked this session, are asked in one request per [_perRequest]
  /// titles (`myLibraryEntry`) and put in the cache.
  Future<KitsuRelationStatuses> statuses(KitsuFranchiseGraph graph) async {
    if (!canEdit) return KitsuRelationStatuses.empty;
    SessionScopedCaches.register(AccountType.kitsu, resetChecked);
    final cache = this.cache;
    await cache.ensureLoaded();
    final missing = <int>[];
    for (final n in graph.nodes.values) {
      final id = int.tryParse(n.mediaId);
      if (id == null) continue;
      final known = cache.entryOf(id, category: n.kind.category, tracker: AccountType.kitsu);
      final removed = cache.isRemoved(id, category: n.kind.category, tracker: AccountType.kitsu);
      if (known == null && !removed && !_checked.contains(_checkKey(n))) missing.add(n.id);
    }
    for (var i = 0; i < missing.length; i += _perRequest) {
      final ids = missing.sublist(i, (i + _perRequest).clamp(0, missing.length));
      try {
        final entries = await (_library ?? _readLibrary)(ids);
        for (final uid in ids) {
          final node = graph.nodes[uid];
          if (node == null) continue;
          _checked.add(_checkKey(node));
          final e = entries[uid];
          if (e != null) _remember(node, e, cache);
        }
      } catch (_) {
        break; // a dead session or the network: the titles show with what the cache knows
      }
    }
    final byKind = <KitsuRelationKind, Map<String, ListEntryView>>{};
    for (final n in graph.nodes.values) {
      final view = viewOf(n, cache);
      if (view != null) (byKind[n.kind] ??= {})[n.mediaId] = view;
    }
    return KitsuRelationStatuses(byKind);
  }

  static String _checkKey(KitsuRelationEntry n) => '${n.kind.name}:${n.mediaId}';

  /// Forgets which titles were asked: on a sign-out or an account switch, and in tests.
  static void resetChecked() => _checked.clear();

  static Future<Map<int, KitsuMyEntry>> _readLibrary(List<int> ids) async {
    final batch = await KitsuGraphql.instance.batch({
      for (final uid in ids)
        'm$uid': '${kitsuRelationKindOf(uid) == KitsuRelationKind.anime ? 'findAnimeById' : 'findMangaById'}'
            '(id: "${kitsuRelationIdOf(uid)}") '
            '{ id myLibraryEntry { id status progress rating reconsuming } }',
    }, auth: true);
    return {
      for (final uid in ids)
        if (KitsuMyEntry.parse(batch['m$uid']?['myLibraryEntry']) case final e?) uid: e,
    };
  }

  static void _remember(KitsuRelationEntry n, KitsuMyEntry e, ListStatusCache cache) => KitsuListStatuses.put(
        int.parse(n.mediaId),
        category: n.kind.category,
        status: e.status,
        score: e.isRated ? KitsuLibrary.scoreOfTwenty(e.rating!) : 0,
        progress: e.progress,
        repeating: e.reconsuming,
        cache: cache,
      );

  /// The list row of [n] from the status cache; null when it is not in the library.
  static ListEntryView? viewOf(KitsuRelationEntry n, ListStatusCache cache) {
    final id = int.tryParse(n.mediaId);
    if (id == null) return null;
    final c = cache.entryOf(id, category: n.kind.category, tracker: AccountType.kitsu);
    final status = ListEntryStatus.fromMal(c?.status);
    if (c == null || status == null) return null;
    return _row(n, status: status, score: c.score, progress: c.progress, repeating: c.repeating);
  }

  static ListEntryView _row(
    KitsuRelationEntry n, {
    ListEntryStatus? status,
    int score = 0,
    int progress = 0,
    bool repeating = false,
  }) =>
      ListEntryView(
        id: int.parse(n.mediaId),
        category: n.kind.category,
        title: n.title,
        imageUrl: n.posterUrl,
        largeImageUrl: n.posterUrl,
        total: n.isMovie ? 1 : (n.episodes ?? 0),
        status: status,
        score: score,
        progress: progress,
        repeating: repeating,
      );

  void open(BuildContext context, KitsuRelationEntry entry) {
    if (onOpen != null) return onOpen!(context, entry);
    unawaited(openKitsuTitle(
      context,
      kind: entry.kind.media,
      id: entry.mediaId,
      title: entry.title,
      posterUrl: entry.posterUrl,
    ));
  }

  /// The Kitsu edit sheet of [entry]; null when nothing changed.
  ///
  /// The sheet reads the user's entry of the title before it shows anything and writes only on
  /// Save or Remove, so a title in the library is never edited as if it were new: nothing is
  /// written blindly from the status this screen shows.
  Future<KitsuRelationEdit?> edit(BuildContext context, KitsuRelationEntry entry) async {
    if (!canEdit) return null;
    final result = _editor != null
        ? await _editor(context, entry)
        : await showKitsuEntrySheet(
            context,
            kind: entry.kind.media,
            mediaId: entry.mediaId,
            title: entry.title,
            total: entry.isMovie ? 1 : (entry.episodes ?? 0),
          );
    switch (result) {
      case KitsuEntrySaved(entry: final saved):
        _checked.add(_checkKey(entry));
        _remember(entry, saved, cache);
        return KitsuRelationEdit(
          entry,
          _row(
            entry,
            status: saved.status,
            score: saved.isRated ? KitsuLibrary.scoreOfTwenty(saved.rating!) : 0,
            progress: saved.progress,
            repeating: saved.reconsuming,
          ),
        );
      case KitsuEntryRemoved():
        KitsuListStatuses.remove(int.parse(entry.mediaId), entry.kind.category, cache: cache);
        return KitsuRelationEdit(entry, null);
      case null:
        return null;
    }
  }
}
