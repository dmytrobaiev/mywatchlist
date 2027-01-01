import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/Simkl/person/simkl_person_routes.dart' show openSimklTmdbTitle;
import 'package:mywatchlist/screens/Simkl/relations/simkl_related_grid_screen.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_relation_graph_screen.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_watch_order_screen.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_relations_service.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_lookup.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_edit_sheet.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart' show openSimklTitle;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';

export 'package:mywatchlist/screens/Simkl/relations/simkl_related_grid_screen.dart' show SimklRelatedGridItem;

/// Opens the watch order of the Simkl title [simklId] (anime relations, a movie's collection or
/// a show's franchise).
Future<void> openSimklWatchOrder(
  BuildContext context, {
  required int simklId,
  required SimklKind kind,
  String? title,
  SimklRelationsLinks links = const SimklRelationsLinks(),
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SimklWatchOrderScreen(simklId: simklId, kind: kind, title: title, links: links),
    ));

/// Opens the relation graph of the Simkl title [simklId], drawn from the titles the watch order
/// walked (no new request when it is open or was opened). [statuses] are the user's list
/// entries the caller already read.
Future<void> openSimklRelationGraph(
  BuildContext context, {
  required int simklId,
  required SimklKind kind,
  String? title,
  SimklListStatuses? statuses,
  SimklRelationsLinks links = const SimklRelationsLinks(),
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SimklRelationGraphScreen(
        simklId: simklId,
        kind: kind,
        title: title,
        statuses: statuses,
        links: links,
      ),
    ));

/// Opens every related title of a page as a grid, one tab per relation; the app bar opens the
/// relation graph of [simklId].
Future<void> openSimklRelatedGrid(
  BuildContext context, {
  required int simklId,
  required SimklKind kind,
  required List<SimklRelatedGridItem> items,
  String? title,
  SimklRelationsLinks links = const SimklRelationsLinks(),
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (ctx) => SimklRelatedGridScreen(
        items: items,
        onOpenGraph: () => openSimklRelationGraph(ctx, simklId: simklId, kind: kind, title: title, links: links),
      ),
    ));

/// What a list edit of a franchise title changed: the entry saved, or null when removed.
@immutable
class SimklRelationEdit {
  final SimklRelationEntry entry;
  final int simklId;
  final ListEntryView? saved;

  const SimklRelationEdit(this.entry, this.simklId, this.saved);
}

/// The user's Simkl list entries of the franchise's kinds, by Simkl id. A collection movie
/// whose Simkl id is not in the franchise is matched through its TMDB id, once Simkl's
/// `/search/id` gave the Simkl id ([tmdbToSimkl]); never by title (the TMDB title is in the
/// app's language, the list's is Simkl's).
@immutable
class SimklListStatuses {
  final Map<SimklKind, Map<int, ListEntryView>> byKind;

  /// TMDB id → Simkl id of the collection movies looked up this session.
  final Map<int, int> tmdbToSimkl;

  const SimklListStatuses(this.byKind, {this.tmdbToSimkl = const {}});

  static const SimklListStatuses empty = SimklListStatuses({});

  /// The Simkl id of [entry], when known.
  int? simklIdOf(SimklRelationEntry entry) =>
      entry.simklId ?? (entry.tmdbId == null ? null : tmdbToSimkl[entry.tmdbId]);

  ListEntryView? of(SimklRelationEntry entry) {
    final id = simklIdOf(entry);
    return id == null ? null : byKind[entry.kind]?[id];
  }

  /// The statuses once [edit] is applied.
  SimklListStatuses withResult(SimklRelationEdit edit) {
    final list = {...?byKind[edit.entry.kind]};
    if (edit.saved == null) {
      list.remove(edit.simklId);
    } else {
      list[edit.simklId] = edit.saved!;
    }
    return SimklListStatuses(
      {...byKind, edit.entry.kind: list},
      tmdbToSimkl: {
        ...tmdbToSimkl,
        if (edit.entry.tmdbId != null && edit.entry.simklId == null) edit.entry.tmdbId!: edit.simklId,
      },
    );
  }
}

/// How the watch order, the graph and the grid reach the rest of the app: the franchise
/// service, the user's lists, opening and editing a title. Tests pass fakes.
class SimklRelationsLinks {
  final SimklRelationsService? _service;
  final bool Function()? _signedIn;
  final Future<List<ListEntryView>> Function(SimklKind kind)? _list;
  final SimklTmdbLookup? _lookup;

  /// Opens a title (tests); the Simkl title page by default.
  final void Function(BuildContext context, SimklRelationEntry entry)? onOpen;

  const SimklRelationsLinks({
    SimklRelationsService? service,
    bool Function()? signedIn,
    Future<List<ListEntryView>> Function(SimklKind kind)? list,
    SimklTmdbLookup? lookup,
    this.onOpen,
  })  : _service = service,
        _signedIn = signedIn,
        _list = list,
        _lookup = lookup;

  SimklRelationsService get service => _service ?? SimklRelationsService.instance;

  /// The list editor is offered (a Simkl session).
  bool get canEdit => (_signedIn ?? _hasSession)();

  static bool _hasSession() => UserSimklV2.instance.getStatus() == AuthStatus.AUTHENTICATED;

  /// The user's list of each of [kinds] (kept by the list service: usually no request). The
  /// Simkl ids of the [unresolved] collection movies (no Simkl id, a TMDB id) are looked up too
  /// (`/search/id`, kept for the session), so their status shows.
  Future<SimklListStatuses> statuses(
    List<SimklKind> kinds, {
    Iterable<SimklRelationEntry> unresolved = const [],
  }) async {
    if (!canEdit) return SimklListStatuses.empty;
    final byKind = <SimklKind, Map<int, ListEntryView>>{};
    final tmdbToSimkl = <int, int>{};
    final pending = [
      for (final e in unresolved)
        if (e.simklId == null && e.tmdbId != null) e,
    ];
    var next = 0;
    Future<void> resolver() async {
      while (next < pending.length) {
        final e = pending[next++];
        try {
          final found = await (_lookup ?? SimklTmdbLookup.instance).find(e.tmdbId!, isTv: !e.isMovie);
          if (found != null) tmdbToSimkl[e.tmdbId!] = found.simklId;
        } catch (_) {
          // Unreachable: the title shows without status; tapping it looks it up again.
        }
      }
    }

    await Future.wait([
      for (final kind in kinds)
        () async {
          try {
            final list = await _entries(kind);
            byKind[kind] = {for (final e in list) e.id: e};
          } catch (_) {
            // A dead session or the network: the titles show without status.
          }
        }(),
      for (var w = 0; w < 3 && w < pending.length; w++) resolver(),
    ]);
    return SimklListStatuses(byKind, tmdbToSimkl: tmdbToSimkl);
  }

  Future<List<ListEntryView>> _entries(SimklKind kind) => (_list ?? (k) => SimklListService.of(k).entries())(kind);

  void open(BuildContext context, SimklRelationEntry entry) {
    if (onOpen != null) return onOpen!(context, entry);
    final id = entry.simklId;
    if (id != null) {
      unawaited(openSimklTitle(context,
          simklId: id, kind: entry.kind, slug: entry.slug, title: entry.title, posterUrl: entry.posterUrl));
    } else if (entry.tmdbId != null) {
      unawaited(openSimklTmdbTitle(context, tmdbId: entry.tmdbId!, isTv: !entry.isMovie, lookup: _lookup));
    }
  }

  /// The list editor of [entry] (a collection movie is looked up on Simkl first); null when
  /// nothing changed. With [quickAdd] (the "+" of a title off the list), Simkl's "Add to list
  /// action" decides: added at once, or the editor.
  ///
  /// [current] is only trusted when it is the entry of the title's Simkl id. Without it the
  /// user's list is read again (kept: usually no request) and the title's real entry, when
  /// there is one, opens in the editor: a title already on the list is never overwritten by the
  /// "+". When the list cannot be read, nothing is written.
  Future<SimklRelationEdit?> edit(
    BuildContext context,
    SimklRelationEntry entry,
    ListEntryView? current, {
    bool quickAdd = false,
  }) async {
    if (!canEdit) return null;
    var id = entry.simklId;
    if (id == null && entry.tmdbId != null) {
      try {
        id = (await (_lookup ?? SimklTmdbLookup.instance).find(entry.tmdbId!, isTv: !entry.isMovie))?.simklId;
      } catch (_) {
        id = null;
      }
    }
    if (id == null || !context.mounted) return null;
    var onList = current != null && current.id == id ? current : null;
    if (onList == null) {
      try {
        onList = (await _entries(entry.kind)).where((e) => e.id == id).firstOrNull;
      } catch (_) {
        return null; // the title's status is unknown: never write blindly
      }
      if (!context.mounted) return null;
    }
    final view = onList ??
        ListEntryView(
          id: id,
          category: entry.kind.category,
          title: entry.title,
          imageUrl: entry.posterUrl,
          largeImageUrl: entry.posterUrl,
          total: entry.isMovie ? 1 : (entry.episodes ?? 0),
        );
    final lists = SimklListService.of(entry.kind);
    final result = quickAdd && view.status == null
        ? await simklAddOrEdit(context, view, service: lists)
        : await showSimklEditSheet(context, view, service: lists);
    return switch (result) {
      ListEditUpdated(entry: final saved) => SimklRelationEdit(entry, id, saved),
      ListEditRemoved() => SimklRelationEdit(entry, id, null),
      ListEditUnchanged() => null,
    };
  }
}
