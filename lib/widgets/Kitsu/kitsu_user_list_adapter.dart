import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuRatingSystem;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_list_service.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/list/kitsu_bulk_edit.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_entry_sheet.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_library_box.dart' show kitsuWriteFailed;
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_rating.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_rows.dart' show kitsuStatusLabel;
import 'package:mywatchlist/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/widgets/user/list/bulk/list_bulk.dart' show confirmBulkRemove;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';

/// Opens the Kitsu edit sheet of a list row (tests replace it).
typedef KitsuListSheet = Future<KitsuEntryResult?> Function(
    BuildContext context, ListEntryView entry, KitsuMyEntry? initial);

/// The signed-in user's Kitsu library on MyAnimeList's list widgets (`UserListView`: status
/// tabs with counts, search, sort / filter sheet, list and grid cards, quick +1 / -1, the edit
/// sheet on a long press, a selection changed or removed at once).
///
/// The whole category is kept by [KitsuListService] (memory, then the copy saved on the device
/// brought up to date with a small delta; a pull to refresh reads it whole), cut by status here
/// and sorted on the device. Edits go through Kitsu's own sheet ([showKitsuEntrySheet]) with
/// every Kitsu field; the quick +1 / -1 sends one PATCH with Kitsu's own rules; a selection
/// changes its status in ONE bulk request and is removed in ONE bulk request.
class KitsuUserListAdapter extends UserListAdapter {
  KitsuUserListAdapter({
    KitsuLibrary? library,
    KitsuListService? lists,
    String? Function()? owner,
    DateTime Function()? clock,
    KitsuListSheet? sheet,
    KitsuRatingSystem Function()? ratingSystem,
    Future<int?> Function(BuildContext context, ListEntryView entry)? askRating,
    Future<KitsuBulkInput?> Function(BuildContext context, int count, bool isAnime, KitsuRatingSystem system)?
        bulkSheet,
    Future<bool> Function(BuildContext context, int count)? confirmRemove,
  })  : _library = library,
        // A given library (tests, another account) gets its own list service on the same client.
        _lists = lists ??
            (library == null ? null : KitsuListService(http: library.http, viewer: library.viewer, owner: owner)),
        _owner = owner ?? (() => UserKitsuV2.instance.username),
        _clock = clock ?? DateTime.now,
        _sheet = sheet,
        _ratingSystem = ratingSystem ?? (() => KitsuRating.current),
        _askRating = askRating ?? _showRatingSheet,
        _bulkSheet = bulkSheet ?? showKitsuBulkSheet,
        _confirmRemove = confirmRemove ?? _defaultConfirmRemove;

  final KitsuLibrary? _library;
  final KitsuListService? _lists;
  final String? Function() _owner;
  final DateTime Function() _clock;
  final KitsuListSheet? _sheet;
  final KitsuRatingSystem Function() _ratingSystem;
  final Future<int?> Function(BuildContext, ListEntryView) _askRating;
  final Future<KitsuBulkInput?> Function(BuildContext, int, bool, KitsuRatingSystem) _bulkSheet;
  final Future<bool> Function(BuildContext, int) _confirmRemove;

  KitsuLibrary get library => _library ?? KitsuLibrary.instance;
  KitsuListService get lists => _lists ?? KitsuListService.instance;

  @override
  AccountType get tracker => AccountType.kitsu;

  @override
  String? get owner => _owner();

  /// The whole list is in memory: pages are free, so ask for big ones.
  @override
  int get maxPageSize => 1000;

  /// The shared sorts without the MAL-only ones (priority, number of scorers).
  @override
  List<ListSortOption> sortOptions(String category) => [
        for (final o in standardSortOptions(isAnime: category == 'anime'))
          if (o.key != ListSortKeys.priority && o.key != ListSortKeys.scorers) o,
      ];

  @override
  String? apiSort(String category, String sortKey, SortDirection direction) => null;

  /// Kitsu gives each anime's episode length (`episodeLength`): the list shows its time line.
  @override
  bool get fillsEpisodeLength => true;

  @override
  Future<ListPage> fetch({
    required String category,
    required ListEntryStatus? status,
    required int offset,
    required int limit,
    String? apiSort,
  }) async {
    // Only a pull to refresh reads the whole list again; any other read takes the kept list
    // (memory, else the saved copy brought up to date with a small delta).
    final force = offset == 0 && _pulled.remove(category);
    final all = await lists.all(category, force: force);
    final inStatus = status == null ? all : [for (final e in all) if (e.status == status) e];
    final end = (offset + limit).clamp(0, inStatus.length);
    final from = offset.clamp(0, inStatus.length);
    return ListPage(inStatus.sublist(from, end), hasMore: end < inStatus.length);
  }

  final Set<String> _pulled = {};

  @override
  void pulledToRefresh(String category, ListEntryStatus? status) => _pulled.add(category);

  /// A saved list shown at a cold start was brought up to date: the tabs read it again.
  @override
  Listenable? get listChanges => lists.revision;

  /// The counts of the whole list (the ones `meta.statusCounts` gives, kept up to date by every
  /// write), with no request of their own.
  @override
  Future<Map<ListEntryStatus, int>?> statusCounts(String category) async {
    try {
      return KitsuListService.countStatuses(await lists.all(category));
    } catch (e) {
      debugPrint('KitsuUserListAdapter.statusCounts failed (${e.runtimeType})');
      return null;
    }
  }

  /// The counts of a library answer's `meta.statusCounts`, null when it has none. A status
  /// Kitsu leaves out counts 0.
  @visibleForTesting
  static Map<ListEntryStatus, int>? parseStatusCounts(Map<String, dynamic> json) {
    final counts = (json['meta'] as Map?)?['statusCounts'];
    if (counts is! Map) return null;
    int n(String key) => (counts[key] as num?)?.toInt() ?? 0;
    return {
      ListEntryStatus.current: n('current'),
      ListEntryStatus.planned: n('planned'),
      ListEntryStatus.completed: n('completed'),
      ListEntryStatus.onHold: n('onHold'),
      ListEntryStatus.dropped: n('dropped'),
    };
  }

  @override
  void open(BuildContext context, ListEntryView entry) {
    openKitsuTitle(
      context,
      kind: entry.isAnime ? KitsuMediaKind.anime : KitsuMediaKind.manga,
      id: '${entry.id}',
      title: entry.title,
      posterUrl: entry.largeImageUrl ?? entry.imageUrl,
    );
  }

  KitsuListEntry? _detail(ListEntryView entry) => lists.detailOf(entry.category, entry.id);

  /// The sheet's entry of a list row, from Kitsu's fields kept with the list.
  static KitsuMyEntry myEntryOf(KitsuListEntry d, {int total = 0}) => KitsuMyEntry(
        id: d.entryId,
        status: d.status,
        progress: d.progress,
        rating: d.ratingTwenty,
        reconsumeCount: d.reconsumeCount,
        reconsuming: d.reconsuming,
        private: d.private,
        notes: d.notes,
        startedAt: d.startedAt,
        finishedAt: d.finishedAt,
        reaction: d.reaction,
        total: total,
        volumesOwned: d.isAnime ? null : d.volumesOwned,
      );

  /// [view] with the library [attributes] just written, and the kept list following it.
  @visibleForTesting
  ListEntryView applyAttributes(ListEntryView view, Map<String, Object?> attributes) {
    lists.put(view.category, view.id, attributes: attributes);
    final kept = lists.keptEntries(view.category);
    final fromList = kept == null ? null : [for (final e in kept) if (e.id == view.id) e];
    final base = fromList != null && fromList.isNotEmpty ? fromList.first : _copyOf(view, attributes);
    return base.copyWith(updatedAt: _clock());
  }

  static ListEntryView _copyOf(ListEntryView view, Map<String, Object?> a) {
    final status = a.containsKey('status') ? listStatusOfKitsu(a['status']) : view.status;
    final rating = a['ratingTwenty'];
    String? day(Object? v) => v is String && v.length >= 10 ? v.substring(0, 10) : null;
    return view.copyWith(
      status: status,
      progress: a['progress'] is num ? (a['progress'] as num).toInt() : null,
      score: a.containsKey('ratingTwenty') ? KitsuLibrary.scoreOfTwenty(rating is num ? rating.toInt() : 0) : null,
      repeating: a['reconsuming'] is bool ? a['reconsuming'] as bool : null,
      timesRewatched: a['reconsumeCount'] is num ? (a['reconsumeCount'] as num).toInt() : null,
      listStartDate: day(a['startedAt']),
      clearListStartDate: a.containsKey('startedAt') && a['startedAt'] == null,
      listFinishDate: day(a['finishedAt']),
      clearListFinishDate: a.containsKey('finishedAt') && a['finishedAt'] == null,
    );
  }

  @override
  Future<ListEditResult> edit(BuildContext context, ListEntryView entry) async {
    final detail = _detail(entry);
    final initial = detail == null ? null : myEntryOf(detail, total: entry.total);
    final sheet = _sheet;
    final result = sheet != null
        ? await sheet(context, entry, initial)
        : await showKitsuEntrySheet(
            context,
            kind: entry.isAnime ? KitsuMediaKind.anime : KitsuMediaKind.manga,
            mediaId: '${entry.id}',
            title: entry.title,
            total: entry.total,
            totalVolumes: entry.totalVolumes,
            initial: initial,
            ratingSystem: _ratingSystem(),
          );
    switch (result) {
      case null:
        return const ListEditUnchanged();
      case KitsuEntryRemoved():
        lists.put(entry.category, entry.id, removed: true);
        return const ListEditRemoved();
      case KitsuEntrySaved(entry: final saved):
        return ListEditUpdated(applyAttributes(entry, kitsuAttributesOf(saved)));
    }
  }

  /// The exact rating of [entry] as the list last saw it (`ratingTwenty`), null when unrated.
  @visibleForTesting
  int? ratingTwentyOf(ListEntryView entry) =>
      _detail(entry)?.ratingTwenty ?? (entry.score > 0 ? entry.score * 2 : null);

  /// Kitsu's short words for the grid chip ("Watching", "Want to read"…).
  @override
  String statusShortLabel(ListEntryStatus status, {required bool isAnime}) =>
      kitsuStatusShortLabel(status, isAnime: isAnime);

  /// Kitsu's words: "Currently watching", "Want to watch"…
  @override
  String statusLabel(ListEntryStatus status, {required bool isAnime}) =>
      kitsuStatusLabel(status, isAnime: isAnime);

  /// The user's rating in the account's system: a face and its word (Simple), stars out of 5
  /// (Regular) or points out of 10 (Advanced).
  @override
  ListScoreText? userScore(ListEntryView entry) {
    final twenty = ratingTwentyOf(entry);
    if (twenty == null || twenty <= 0) return null;
    final system = _ratingSystem();
    return ListScoreText(
      KitsuRating.text(twenty, system),
      icon: switch (system) {
        KitsuRatingSystem.simple => KitsuRating.simpleIcon(KitsuRating.simpleIndex(twenty)),
        KitsuRatingSystem.regular => Icons.star_rounded,
        KitsuRatingSystem.advanced => null,
      },
      spoken: KitsuRating.spoken(twenty, system),
    );
  }

  /// The community score as Kitsu writes it: a percentage ("88%").
  @override
  ListScoreText? meanScore(ListEntryView entry) {
    final mean = entry.meanScore;
    if (mean == null || mean <= 0) return null;
    final percent = NumberFormat.percentPattern(Intl.getCurrentLocale()).format(mean / 10);
    return ListScoreText(percent,
        icon: Icons.favorite_rounded, spoken: S.current.Tlh_Community_Approval(percent));
  }

  /// The user's reaction to the title (Kitsu's 140-character review).
  @override
  List<ListCardBadge> cardBadges(ListEntryView entry) {
    final reaction = _detail(entry)?.reaction;
    if (reaction == null) return const [];
    return [
      ListCardBadge(
        icon: Icons.chat_bubble_rounded,
        label: reaction,
        detail: S.current.Tlh_Your_Reaction(reaction),
      ),
    ];
  }

  /// After the +1 that completes an unrated title, asks for the rating in the account's system,
  /// as Kitsu does, and writes it only when the viewer picks one.
  @override
  Future<ListEntryView?> afterStep(BuildContext context, ListEntryView saved,
      {required ListEntryView before}) async {
    final completed =
        saved.status == ListEntryStatus.completed && before.status != ListEntryStatus.completed;
    if (!completed || (ratingTwentyOf(saved) ?? 0) > 0) return null;
    final picked = await _askRating(context, saved);
    if (picked == null || picked <= 0) return null;
    final id = _detail(saved)?.entryId;
    try {
      if (id == null) throw const KitsuHttpError(404);
      final answered = await library.update(id, {'ratingTwenty': picked});
      return applyAttributes(saved, answered);
    } catch (e) {
      debugPrint('KitsuUserListAdapter.afterStep failed (${e.runtimeType})');
      if (context.mounted) kitsuWriteFailed(context);
      return null;
    }
  }

  static Future<int?> _showRatingSheet(BuildContext context, ListEntryView entry) =>
      showKitsuRatingSheet(context, title: S.current.Kr_Completed_Rate);

  @override
  bool canStep(ListEntryView entry) => entry.status != null;

  /// The attributes a +1 / -1 of [entry] sends, with Kitsu's rules: the last episode completes
  /// the entry (a rewatch ends and counts), the first one of a planned entry starts it; with the
  /// automatic dates, an empty start or finish date becomes today.
  @visibleForTesting
  Map<String, Object?> stepAttributes(ListEntryView entry, int delta, {KitsuListEntry? detail}) {
    var progress = entry.progress + delta;
    if (progress < 0) progress = 0;
    if (entry.total > 0 && progress > entry.total) progress = entry.total;
    final autoDates = Preferences.general.autoAddStartEndDate;
    final today = kitsuTimestamp(kitsuDay(DateTime.utc(_clock().year, _clock().month, _clock().day)));
    final out = <String, Object?>{'progress': progress};
    final reconsuming = detail?.reconsuming ?? entry.repeating;
    if (delta > 0 && entry.total > 0 && progress >= entry.total && entry.status != ListEntryStatus.completed) {
      out['status'] = kitsuStatusOf(ListEntryStatus.completed);
      if (reconsuming) {
        out['reconsuming'] = false;
        out['reconsumeCount'] = (detail?.reconsumeCount ?? entry.timesRewatched) + 1;
      }
      final finished = entry.listFinishDate;
      if (autoDates && (finished == null || finished.isEmpty || reconsuming)) out['finishedAt'] = today;
    } else if (delta > 0 && entry.status == ListEntryStatus.planned && progress > 0) {
      out['status'] = kitsuStatusOf(ListEntryStatus.current);
      final started = entry.listStartDate;
      if (autoDates && (started == null || started.isEmpty)) out['startedAt'] = today;
    }
    return out;
  }

  @override
  Future<ListEntryView> step(ListEntryView entry, int delta) async {
    final detail = _detail(entry);
    final id = detail?.entryId ?? await library.entryIdOf(entry.id, isAnime: entry.isAnime);
    if (id == null) throw const KitsuHttpError(404);
    final answered = await library.update(id, stepAttributes(entry, delta, detail: detail));
    return applyAttributes(entry, answered);
  }

  // Selection ---------------------------------------------------------------

  /// The user's own Kitsu library: titles can be picked and changed or removed at once.
  @override
  bool get selectable => owner != null;

  /// The bulk sheet (status, rating, private); the status of every picked title in ONE
  /// `PATCH /library-entries/_bulk`, the other fields one PATCH per title. The titles that
  /// failed are named; a failed bulk status is not sent again.
  @override
  Future<void> bulkEdit(
    BuildContext context,
    List<ListEntryView> picked, {
    required void Function(ListEntryView old, ListEntryView saved) onSaved,
  }) async {
    if (picked.isEmpty) return;
    final isAnime = picked.first.isAnime;
    final input = await _bulkSheet(context, picked.length, isAnime, _ratingSystem());
    if (input == null || input.isEmpty || !context.mounted) return;
    await runKitsuBulk(context, total: picked.length, work: (onProgress) => applyBulkEdit(picked, input, onSaved: onSaved, onProgress: onProgress));
  }

  /// The writes of [bulkEdit] for [picked] (no dialog).
  @visibleForTesting
  Future<KitsuBulkOutcome> applyBulkEdit(
    List<ListEntryView> picked,
    KitsuBulkInput input, {
    required void Function(ListEntryView old, ListEntryView saved) onSaved,
    void Function(int done)? onProgress,
  }) async {
    final failed = <ListEntryView>[];
    final known = <ListEntryView, String>{};
    for (final e in picked) {
      final id = _detail(e)?.entryId;
      if (id == null) {
        failed.add(e);
      } else {
        known[e] = id;
      }
    }
    final current = {for (final e in known.keys) e.id: e};
    final status = input.status;
    if (status != null && known.isNotEmpty) {
      try {
        await library.bulkStatus(known.values.toList(), status);
      } on KitsuSessionExpired {
        return KitsuBulkOutcome(0, picked, sessionExpired: true);
      } catch (_) {
        // One request: nothing was saved; it is not sent again.
        return KitsuBulkOutcome(0, picked);
      }
      for (final e in known.keys) {
        current[e.id] = applyAttributes(e, {'status': kitsuStatusOf(status)});
      }
    }
    final rest = input.perTitle;
    var done = 0;
    var expired = false;
    for (final e in known.keys) {
      if (rest.isNotEmpty && !expired) {
        try {
          final answered = await library.update(known[e]!, rest);
          current[e.id] = applyAttributes(current[e.id]!, answered);
        } on KitsuSessionExpired {
          expired = true;
          failed.add(e);
        } catch (_) {
          failed.add(e);
        }
      } else if (rest.isNotEmpty) {
        failed.add(e);
      }
      if (!failed.contains(e)) done++;
      // What was saved (a status, a rating) shows, even when another field failed.
      if (status != null || !failed.contains(e)) onSaved(e, current[e.id]!);
      onProgress?.call(done + failed.length);
    }
    return KitsuBulkOutcome(done, failed, sessionExpired: expired);
  }

  static Future<bool> _defaultConfirmRemove(BuildContext context, int count) =>
      confirmBulkRemove(context, count, description: S.current.Kli_Remove_Desc);

  /// Asks, then removes every picked title in ONE `DELETE /library-entries/_bulk`.
  @override
  Future<void> bulkRemove(
    BuildContext context,
    List<ListEntryView> picked, {
    required void Function(ListEntryView removed) onRemoved,
  }) async {
    if (picked.isEmpty) return;
    if (!await _confirmRemove(context, picked.length) || !context.mounted) return;
    await runKitsuBulk(context, total: picked.length, work: (_) => applyBulkRemove(picked, onRemoved: onRemoved));
  }

  /// The write of [bulkRemove] for [picked] (no dialog).
  @visibleForTesting
  Future<KitsuBulkOutcome> applyBulkRemove(List<ListEntryView> picked,
      {required void Function(ListEntryView removed) onRemoved}) async {
    final failed = <ListEntryView>[];
    final known = <ListEntryView, String>{};
    for (final e in picked) {
      final id = _detail(e)?.entryId;
      if (id == null) {
        failed.add(e);
      } else {
        known[e] = id;
      }
    }
    if (known.isEmpty) return KitsuBulkOutcome(0, failed);
    try {
      await library.bulkRemove(known.values.toList());
    } on KitsuSessionExpired {
      return KitsuBulkOutcome(0, picked, sessionExpired: true);
    } catch (_) {
      return KitsuBulkOutcome(0, picked);
    }
    for (final e in known.keys) {
      lists.put(e.category, e.id, removed: true);
      onRemoved(e);
    }
    return KitsuBulkOutcome(known.length, failed);
  }

  @override
  bool isSessionExpired(Object error) => error is KitsuSessionExpired;

  @override
  Future<void> signInAgain(BuildContext context) =>
      AppRoutes.signInAgain(context, AccountType.kitsu);
}

/// A list status in the few letters of the grid card's chip, in Kitsu's own words.
String kitsuStatusShortLabel(ListEntryStatus status, {required bool isAnime}) {
  final s = S.current;
  return switch (status) {
    ListEntryStatus.current => isAnime ? s.Kpl_Short_Watching : s.Kpl_Short_Reading,
    ListEntryStatus.planned => s.Kpl_Short_Planned,
    ListEntryStatus.completed => s.Kpl_Short_Completed,
    ListEntryStatus.onHold => s.Kpl_Short_On_Hold,
    ListEntryStatus.dropped => s.Kpl_Short_Dropped,
  };
}
