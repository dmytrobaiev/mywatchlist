import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/pages/Anilist/anilist_media_page.dart' show openAnilistMediaPage;
import 'package:mywatchlist/screens/Anilist/relations/anilist_relation_graph_screen.dart';
import 'package:mywatchlist/screens/Anilist/relations/anilist_watch_order_screen.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_relations_service.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/user_anilist_v2.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_entry_editor.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Opens the watch order of the AniList title [mediaId] ([title] in the app bar while it
/// loads); [graph] opens its relation graph instead. Both are drawn from one walk of the
/// franchise (`AnilistRelationsService`): opening the other one afterwards asks nothing.
Future<void> openAnilistWatchOrder(
  BuildContext context, {
  required int mediaId,
  required String title,
  bool graph = false,
  bool manga = false,
  AnilistRelationsLinks links = const AnilistRelationsLinks(),
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => graph
          ? AnilistRelationGraphScreen(mediaId: mediaId, title: title, links: links)
          : AnilistWatchOrderScreen(mediaId: mediaId, title: title, links: links, manga: manga),
    ));

/// Opens the relation graph of the AniList title [mediaId]. [statuses] are the user's list
/// entries the caller already read.
Future<void> openAnilistRelationGraph(
  BuildContext context, {
  required int mediaId,
  String? title,
  AnilistListStatuses? statuses,
  AnilistRelationsLinks links = const AnilistRelationsLinks(),
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AnilistRelationGraphScreen(
        mediaId: mediaId,
        title: title,
        statuses: statuses,
        links: links,
      ),
    ));

/// What a list edit of a franchise title changed: the entry saved, or null when removed.
@immutable
class AnilistRelationEdit {
  final AnilistRelationEntry entry;
  final ListEntryView? saved;

  const AnilistRelationEdit(this.entry, this.saved);
}

/// The user's AniList list entries of the franchise's media types, by media id.
@immutable
class AnilistListStatuses {
  final Map<AnilistRelationKind, Map<int, ListEntryView>> byKind;

  const AnilistListStatuses(this.byKind);

  static const AnilistListStatuses empty = AnilistListStatuses({});

  ListEntryView? of(AnilistRelationEntry entry) => byKind[entry.kind]?[entry.id];

  /// The statuses once [edit] is applied.
  AnilistListStatuses withResult(AnilistRelationEdit edit) {
    final list = {...?byKind[edit.entry.kind]};
    if (edit.saved == null) {
      list.remove(edit.entry.id);
    } else {
      list[edit.entry.id] = edit.saved!;
    }
    return AnilistListStatuses({...byKind, edit.entry.kind: list});
  }
}

/// Opens the editor of a title: [view] is its list row, [detail] AniList's fields of the
/// entry (null = not on the list), [options] the account's list settings. Pops what was done.
typedef AnilistRelationsEditor = Future<AnilistEditResult?> Function(
  BuildContext context,
  ListEntryView view,
  AnilistListEntry? detail,
  AnilistListOptions options,
);

/// How the watch order and the graph reach the rest of the app: the franchise service, the
/// user's lists, opening and editing a title. Tests pass fakes.
class AnilistRelationsLinks {
  final AnilistRelationsService? _service;
  final bool Function()? _signedIn;
  final AnilistListService? _lists;
  final AnilistRelationsEditor? _editor;

  /// Opens a title (tests); the AniList title page by default.
  final void Function(BuildContext context, AnilistRelationEntry entry)? onOpen;

  const AnilistRelationsLinks({
    AnilistRelationsService? service,
    bool Function()? signedIn,
    AnilistListService? lists,
    AnilistRelationsEditor? editor,
    this.onOpen,
  })  : _service = service,
        _signedIn = signedIn,
        _lists = lists,
        _editor = editor;

  AnilistRelationsService get service => _service ?? AnilistRelationsService.instance;
  AnilistListService get lists => _lists ?? AnilistListService.instance;

  /// The list editor is offered (an AniList session).
  bool get canEdit => (_signedIn ?? _hasSession)();

  static bool _hasSession() => UserAnilistV2.instance.status == AuthStatus.AUTHENTICATED;

  /// The user's list of each of [kinds]: the rows the list service holds when it has them
  /// (no request, even past its one-minute freshness: the app's own edits are put in them),
  /// else one read of the list.
  Future<AnilistListStatuses> statuses(List<AnilistRelationKind> kinds) async {
    if (!canEdit) return AnilistListStatuses.empty;
    final byKind = <AnilistRelationKind, Map<int, ListEntryView>>{};
    await Future.wait([
      for (final kind in kinds)
        () async {
          try {
            final list = lists.keptEntries(kind.category) ?? await lists.all(kind.category);
            byKind[kind] = {for (final e in list) e.id: e};
          } catch (_) {
            // A dead session or the network: the titles show without status.
          }
        }(),
    ]);
    return AnilistListStatuses(byKind);
  }

  void open(BuildContext context, AnilistRelationEntry entry) {
    if (onOpen != null) return onOpen!(context, entry);
    unawaited(openAnilistMediaPage(context, id: entry.id, title: entry.title, coverUrl: entry.posterUrl));
  }

  /// The AniList editor of [entry]; null when nothing changed.
  ///
  /// The editor only opens on what AniList holds: [current] is trusted when it is the entry
  /// of the title, and its AniList fields are read from the list (kept: usually no request,
  /// once more when they are missing). When the list cannot be read, or the title is on the
  /// list but its fields are unknown, nothing opens: a title on the list is never edited as
  /// if it were new.
  Future<AnilistRelationEdit?> edit(
    BuildContext context,
    AnilistRelationEntry entry,
    ListEntryView? current,
  ) async {
    if (!canEdit) return null;
    final category = entry.kind.category;
    var onList = current != null && current.id == entry.id ? current : null;
    AnilistListEntry? detail = lists.detailOf(category, entry.id);
    try {
      if (onList == null || detail == null) {
        onList = (await lists.all(category)).where((e) => e.id == entry.id).firstOrNull;
        detail = lists.detailOf(category, entry.id);
        if (onList != null && detail == null) {
          onList = (await lists.all(category, force: true)).where((e) => e.id == entry.id).firstOrNull;
          detail = lists.detailOf(category, entry.id);
        }
      }
    } catch (_) {
      return null; // the title's status is unknown: never write blindly
    }
    if (onList != null && detail == null) return null;
    if (!context.mounted) return null;
    final view = onList ??
        ListEntryView(
          id: entry.id,
          category: category,
          title: entry.title,
          imageUrl: entry.posterUrl,
          largeImageUrl: entry.posterUrl,
          mediaType: anilistMediaType(entry.format),
          total: entry.isMovie ? 1 : (entry.episodes ?? 0),
        );
    final options = lists.optionsOf(category) ?? const AnilistListOptions();
    final result = _editor != null
        ? await _editor(context, view, detail, options)
        : await showAnilistEntryEditor(context, entry: view, detail: detail, options: options);
    switch (result) {
      case AnilistEditSaved(detail: final saved):
        final row = anilistApplyDetail(view, saved);
        lists.put(row, detail: saved);
        return AnilistRelationEdit(entry, row);
      case AnilistEditRemoved():
        lists.put(view, removed: true);
        return AnilistRelationEdit(entry, null);
      case null:
        return null;
    }
  }
}
