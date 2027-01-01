import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/services/tracker_sync_service.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_bulk_edit.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_entry_editor.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_list_look.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_links.dart' show openAnilistTitle;
import 'package:mywatchlist/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/widgets/common/select/select_option.dart';
import 'package:mywatchlist/widgets/user/list/bulk/list_bulk.dart'
    show BulkResult, confirmBulkRemove, runBulkWithProgress;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';
import 'package:mywatchlist/widgets/user/sync/sync_entry.dart';

/// Sort keys only AniList has (sorted on the device from the AniList fields of each row).
abstract final class AnilistSortKeys {
  static const added = 'al_added';
  static const finished = 'al_finished';
  static const repeat = 'al_repeat';
  static const exactScore = 'al_score';
  static const exactPriority = 'al_priority';

  static const all = {added, finished, repeat, exactScore, exactPriority};
}

/// Filter facets only AniList has (from the AniList fields of each row).
abstract final class AnilistFacetKeys {
  /// The account's custom lists of the category (an entry can be on several).
  static const customList = 'al_custom_list';
}

/// The signed-in user's AniList lists for MyAnimeList's list widgets (`UserListView`: status
/// tabs with counts, search, sort / filter sheet, list and grid cards, quick +1, selection).
///
/// AniList answers a whole category at once, so the list is loaded whole
/// ([AnilistListService] keeps it for a minute with AniList's own fields of each row), cut by
/// status here and sorted on the device. An entry hidden from the status lists shows in "All"
/// only; the custom lists are a filter of the sheet. Edits go through the AniList editor
/// (`showAnilistEntryEditor`: all 16 fields of `SaveMediaListEntry`); the quick +1 / -1 sends
/// the progress alone (never the score, never a Rewatching status turned into Watching); a
/// selection is edited in one `UpdateMediaListEntries`.
class AnilistUserListAdapter extends UserListAdapter {
  AnilistUserListAdapter({
    AnilistListService? service,
    TrackerSyncService? sync,
    AnilistListWrite? write,
    DateTime Function()? clock,
    Future<SyncEntry?> Function(BuildContext context, ListEntryView entry, SyncEntry initial)?
        editor,
    Future<AnilistEditResult?> Function(
            BuildContext context, ListEntryView entry, AnilistListEntry? detail)?
        anilistEditor,
    Future<void> Function(BuildContext context, {required String category, required int id})?
        opener,
    this.askBeforeComplete = false,
    Future<bool?> Function(BuildContext context, ListEntryView entry)? askComplete,
    Future<AnilistBulkInput?> Function(
            BuildContext context, int count, bool isAnime, AnilistListOptions options)?
        bulkSheet,
  })  : _askComplete = askComplete,
        _bulkSheet = bulkSheet,
        _service = service,
        _sync = sync,
        _write = write,
        _clock = clock ?? DateTime.now,
        _editor = editor,
        _anilistEditor = anilistEditor,
        _opener = opener;

  /// Opens a row's title (tests replace it). Owner rule: an AniList row opens the native
  /// AniList title page ([openAnilistTitle]), never the MyAnimeList page, even when AniList
  /// knows its MAL id.
  final Future<void> Function(BuildContext context, {required String category, required int id})?
      _opener;

  /// Test hook in the shared editor's terms (status, score, progress, dates).
  final Future<SyncEntry?> Function(BuildContext, ListEntryView, SyncEntry)? _editor;

  /// Replaces the AniList editor sheet (tests); null opens `showAnilistEntryEditor`.
  final Future<AnilistEditResult?> Function(BuildContext, ListEntryView, AnilistListEntry?)?
      _anilistEditor;

  /// A +1 that reaches the last episode (chapter) only moves the progress; then the list asks
  /// whether to complete the entry ([afterStep]), as AniList's own apps do.
  final bool askBeforeComplete;

  /// Replaces the "Mark as completed?" dialog (tests).
  final Future<bool?> Function(BuildContext context, ListEntryView entry)? _askComplete;

  /// Replaces the bulk edit sheet (tests).
  final Future<AnilistBulkInput?> Function(
      BuildContext context, int count, bool isAnime, AnilistListOptions options)? _bulkSheet;

  final AnilistListService? _service;
  final TrackerSyncService? _sync;
  final AnilistListWrite? _write;
  final DateTime Function() _clock;

  AnilistListService get lists => _service ?? AnilistListService.instance;
  AnilistListWrite get writer => _write ?? AnilistListWrite.instance;
  TrackerSyncService get _tracker => _sync ?? TrackerSyncService.instance;

  @override
  AccountType get tracker => AccountType.anilist;

  @override
  String? get owner => lists.owner;

  /// The whole list is in memory: pages are free, so ask for big ones.
  @override
  int get maxPageSize => 1000;

  @override
  List<ListSortOption> sortOptions(String category) {
    final isAnime = category == 'anime';
    final standard = standardSortOptions(isAnime: isAnime);
    return [
      for (final o in standard)
        // AniList keeps the exact score and a 0-5 priority: sort on those.
        if (o.key == ListSortKeys.score)
          ListSortOption(AnilistSortKeys.exactScore, o.label)
        else if (o.key == ListSortKeys.priority)
          ListSortOption(AnilistSortKeys.exactPriority, o.label)
        else
          o,
      ListSortOption(AnilistSortKeys.added, S.current.Alf_Sort_Added),
      ListSortOption(AnilistSortKeys.finished, S.current.Alf_Sort_Finished),
      ListSortOption(AnilistSortKeys.repeat,
          isAnime ? S.current.Edit_Times_Rewatched : S.current.Edit_Times_Reread),
    ];
  }

  @override
  String? apiSort(String category, String sortKey, SortDirection direction) => null;

  /// AniList gives each anime's episode length (`duration`): the list shows its time line.
  @override
  bool get fillsEpisodeLength => true;

  /// The account's score format of [category] (AniList's default, POINT_10, until loaded).
  AnilistScoreFormat scoreFormatOf(String category) =>
      lists.optionsOf(category)?.scoreFormat ?? AnilistScoreFormat.point10;

  /// AniList's words: "Planning", "Paused".
  @override
  String statusLabel(ListEntryStatus status, {required bool isAnime}) =>
      AnilistLabels.listStatus(anilistStatusValueOfShared(status), anime: isAnime);

  /// The user's score in the account's format (`85`, `8.5`, `8`, stars, a face), from the
  /// exact 0-100 value AniList keeps, never the rounded 0-10 of the shared row.
  @override
  ListScoreText? userScore(ListEntryView entry) {
    final raw = lists.detailOf(entry.category, entry.id)?.scoreRaw ?? entry.score * 10;
    return anilistUserScoreText(raw, scoreFormatOf(entry.category));
  }

  /// AniList's community score as a percentage (`82%`).
  @override
  ListScoreText? meanScore(ListEntryView entry) => anilistPercentText(entry);

  /// Notes, private, priority.
  @override
  List<ListCardBadge> cardBadges(ListEntryView entry) =>
      anilistBadgesOf(lists.detailOf(entry.category, entry.id));

  /// [entries] sorted by an [AnilistSortKeys] key from their AniList fields; other keys are
  /// left to the shared sort. Entries without a value go last whatever the direction.
  List<ListEntryView> sortByAnilist(
      List<ListEntryView> entries, String category, String key, SortDirection direction) {
    if (!AnilistSortKeys.all.contains(key)) return entries;
    Comparable<dynamic>? value(ListEntryView e) {
      final d = lists.detailOf(category, e.id);
      if (d == null) return null;
      return switch (key) {
        AnilistSortKeys.added => d.createdAt?.millisecondsSinceEpoch,
        AnilistSortKeys.finished => _dateKey(d.completedAt),
        AnilistSortKeys.repeat => d.repeat == 0 ? null : d.repeat,
        AnilistSortKeys.exactScore => d.scoreRaw == 0 ? null : d.scoreRaw,
        AnilistSortKeys.exactPriority => d.priority == 0 ? null : d.priority,
        _ => null,
      };
    }

    final keyed = [for (var i = 0; i < entries.length; i++) (entries[i], value(entries[i]), i)];
    final asc = direction == SortDirection.ascending;
    keyed.sort((a, b) {
      final va = a.$2, vb = b.$2;
      if (va == null && vb == null) return a.$3.compareTo(b.$3);
      if (va == null) return 1;
      if (vb == null) return -1;
      final c = va.compareTo(vb);
      if (c != 0) return asc ? c : -c;
      final t = a.$1.title.toLowerCase().compareTo(b.$1.title.toLowerCase());
      return t != 0 ? t : a.$3.compareTo(b.$3);
    });
    return [for (final k in keyed) k.$1];
  }

  @override
  List<ListEntryView> sortList(
    List<ListEntryView> entries,
    String category,
    String key,
    SortDirection direction, {
    DateTime? now,
  }) =>
      AnilistSortKeys.all.contains(key)
          ? sortByAnilist(entries, category, key, direction)
          : super.sortList(entries, category, key, direction, now: now);

  /// The account's custom lists of [category], once the list is loaded.
  List<String> customListsOf(String category) => lists.optionsOf(category)?.customLists ?? const [];

  /// The custom lists, as anilist.co's list menu has them: a filter of the sheet.
  @override
  List<ListFilterFacet> extraFacets(String category, List<ListEntryView> loaded) {
    final names = customListsOf(category);
    if (names.isEmpty) return const [];
    return [
      ListFilterFacet(
        key: AnilistFacetKeys.customList,
        label: S.current.Alf_Custom_Lists,
        icon: Icons.folder_special_outlined,
        options: [for (final n in names) SelectOption(n, n)],
        allowExclude: true,
      ),
    ];
  }

  @override
  Set<String>? facetValues(ListEntryView entry, String key) => key == AnilistFacetKeys.customList
      ? {...?lists.detailOf(entry.category, entry.id)?.customLists}
      : null;

  /// Whether [entry] is hidden from the status lists (it is on custom lists only).
  bool hiddenFromStatusLists(ListEntryView entry) =>
      lists.detailOf(entry.category, entry.id)?.hiddenFromStatusLists ?? false;

  static String? _dateKey(String? date) {
    if (date == null || date.isEmpty) return null;
    final parts = date.split('-');
    while (parts.length < 3) {
      parts.add('00');
    }
    return parts.take(3).map((p) => p.padLeft(2, '0')).join('-');
  }

  @override
  Future<ListPage> fetch({
    required String category,
    required ListEntryStatus? status,
    required int offset,
    required int limit,
    String? apiSort,
  }) async {
    // Only a pull to refresh ([pulledToRefresh]) reads the whole list again. Any other read
    // (a tab shown again, the list page opened again, a quiet reload) takes the kept list:
    // from memory, else the saved copy, brought up to date with one small request when older
    // than the service's `keepFor`.
    final force = offset == 0 && _pulled.remove(category);
    final all = await lists.all(category, force: force);
    // As on anilist.co, an entry hidden from the status lists is only in "All" (and its
    // custom lists, the filter).
    final inStatus = status == null
        ? all
        : [for (final e in all) if (e.status == status && !hiddenFromStatusLists(e)) e];
    final end = (offset + limit).clamp(0, inStatus.length);
    final from = offset.clamp(0, inStatus.length);
    return ListPage(inStatus.sublist(from, end), hasMore: end < inStatus.length);
  }

  /// The categories pulled to refresh whose first page was not read yet.
  final Set<String> _pulled = {};

  /// The next first page of [category] reads the whole list from AniList.
  @override
  void pulledToRefresh(String category, ListEntryStatus? status) => _pulled.add(category);

  /// A saved list shown at a cold start was brought up to date: the tabs read it again.
  @override
  Listenable? get listChanges => lists.revision;

  @override
  Future<Map<ListEntryStatus, int>?> statusCounts(String category) async {
    try {
      final all = await lists.all(category);
      return AnilistListService.countStatuses([
        for (final e in all)
          if (!hiddenFromStatusLists(e)) e,
      ]);
    } catch (_) {
      return null;
    }
  }

  @override
  void open(BuildContext context, ListEntryView entry) {
    final opener = _opener;
    if (opener != null) {
      opener(context, category: entry.category, id: entry.id);
    } else {
      openAnilistTitle(context,
          category: entry.category, id: entry.id, title: entry.title, coverUrl: entry.imageUrl);
    }
  }

  static SyncEntry _syncEntryOf(ListEntryView e, AnilistListEntry? d) => SyncEntry(
        status: e.status?.malValue(isAnime: e.isAnime),
        score: d != null
            ? (d.scoreRaw > 0 ? d.scoreRaw / 10 : null)
            : (e.score > 0 ? e.score.toDouble() : null),
        progress: e.progress,
        volumes: e.isAnime ? null : e.progressVolumes,
        startDate: e.listStartDate,
        finishDate: e.listFinishDate,
        repeat: d?.repeat,
        notes: d?.notes,
        entryId: d?.entryId.toString(),
      );

  /// [view] with the list fields of [saved] (what the shared editor answered).
  @visibleForTesting
  ListEntryView applySaved(ListEntryView view, SyncEntry saved) {
    final status = ListEntryStatus.fromMal(saved.status);
    return view.copyWith(
      status: status,
      clearStatus: status == null,
      score: saved.score == null ? 0 : saved.score!.round().clamp(0, 10).toInt(),
      progress: saved.progress ?? view.progress,
      progressVolumes: view.isAnime ? 0 : (saved.volumes ?? view.progressVolumes),
      listStartDate: saved.startDate ?? view.listStartDate,
      listFinishDate: saved.finishDate ?? view.listFinishDate,
      updatedAt: _clock(),
    );
  }

  /// [view] after AniList saved [detail]: the row and the kept list follow it.
  ListEntryView applyDetail(ListEntryView view, AnilistListEntry detail) {
    // AniList answers `updatedAt`; a test fake may not: the row still sorts as just edited.
    final d = detail.updatedAt == null ? _stamped(detail) : detail;
    final updated = anilistApplyDetail(view, d);
    lists.put(updated, detail: d);
    return updated;
  }

  AnilistListEntry _stamped(AnilistListEntry d) => AnilistListEntry(
        entryId: d.entryId,
        mediaId: d.mediaId,
        category: d.category,
        status: d.status,
        scoreRaw: d.scoreRaw,
        progress: d.progress,
        progressVolumes: d.progressVolumes,
        repeat: d.repeat,
        priority: d.priority,
        private: d.private,
        hiddenFromStatusLists: d.hiddenFromStatusLists,
        notes: d.notes,
        customLists: d.customLists,
        advancedScores: d.advancedScores,
        startedAt: d.startedAt,
        completedAt: d.completedAt,
        createdAt: d.createdAt,
        updatedAt: _clock(),
        format: d.format,
      );

  @override
  Future<ListEditResult> edit(BuildContext context, ListEntryView entry) async {
    final detail = lists.detailOf(entry.category, entry.id);
    final legacy = _editor;
    if (legacy != null) {
      final saved = await legacy(context, entry, _syncEntryOf(entry, detail));
      if (saved == null) return const ListEditUnchanged();
      if (saved.isRemoved) {
        lists.put(entry, removed: true);
        return const ListEditRemoved();
      }
      final updated = applySaved(entry, saved);
      lists.put(updated);
      return ListEditUpdated(updated);
    }
    final result = _anilistEditor != null
        ? await _anilistEditor(context, entry, detail)
        : await showAnilistEntryEditor(
            context,
            entry: entry,
            detail: detail,
            options: lists.optionsOf(entry.category) ?? const AnilistListOptions(),
            write: writer,
          );
    switch (result) {
      case null:
        return const ListEditUnchanged();
      case AnilistEditRemoved():
        // Deleted from AniList: forget the row in the kept list, drop it from the screen.
        lists.put(entry, removed: true);
        return const ListEditRemoved();
      case AnilistEditSaved(detail: final saved):
        return ListEditUpdated(applyDetail(entry, saved));
    }
  }

  @override
  bool canStep(ListEntryView entry) => entry.status != null;

  /// Whether a +1 of [entry] reaches its last episode (chapter) and would complete it: the
  /// list asks first, as AniList's own apps do.
  bool completesOnStep(ListEntryView entry, int delta) =>
      delta > 0 &&
      entry.total > 0 &&
      entry.progress + delta >= entry.total &&
      entry.status != ListEntryStatus.completed;

  /// Adds [delta] episodes. Reaching the total completes the entry (with today's finish date)
  /// unless [complete] is false, then only the progress moves; the first episode of a Planning
  /// entry makes it Watching (Reading) and fills an empty start date.
  @override
  Future<ListEntryView> step(ListEntryView entry, int delta, {bool complete = true}) async {
    var progress = entry.progress + delta;
    if (progress < 0) progress = 0;
    if (entry.total > 0 && progress > entry.total) progress = entry.total;
    final completes =
        complete && !askBeforeComplete && entry.total > 0 && progress >= entry.total && delta > 0;
    return _saveProgress(entry, progress, completes: completes);
  }

  /// Completes [entry] after the list asked ([afterStep]): every episode (chapter), today's
  /// finish date when empty and one more rewatch for a Rewatching entry.
  Future<ListEntryView> completeEntry(ListEntryView entry) =>
      _saveProgress(entry, entry.total > 0 ? entry.total : entry.progress, completes: true);

  /// Once a +1 reached the last episode with [askBeforeComplete], asks whether to complete
  /// the entry and completes it on yes.
  @override
  Future<ListEntryView?> afterStep(
    BuildContext context,
    ListEntryView saved, {
    required ListEntryView before,
  }) async {
    if (!askBeforeComplete ||
        saved.total <= 0 ||
        saved.progress < saved.total ||
        before.progress >= saved.total ||
        saved.status == ListEntryStatus.completed) {
      return null;
    }
    final ask = _askComplete ?? _defaultAskComplete;
    final yes = await ask(context, saved);
    if (yes != true || !context.mounted) return null;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      return await completeEntry(saved);
    } catch (e) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(anilistWriteError(e))));
      return null;
    }
  }

  static Future<bool?> _defaultAskComplete(BuildContext context, ListEntryView entry) =>
      showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(S.current.Ald_Complete_Title),
          content: Text(entry.title, maxLines: 3, overflow: TextOverflow.ellipsis),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(S.current.Ald_Complete_Only_Progress),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(S.current.Ald_Complete_Yes),
            ),
          ],
        ),
      );

  Future<ListEntryView> _saveProgress(ListEntryView entry, int progress, {required bool completes}) async {
    final detail = lists.detailOf(entry.category, entry.id);
    final repeating = entry.repeating || (detail?.isRepeating ?? false);
    // A null status is not sent: a Rewatching entry stays Rewatching.
    String? status = repeating ? null : entry.status?.malValue(isAnime: entry.isAnime);
    int? repeat;
    var finish = entry.listFinishDate;
    final today = _today();
    var start = entry.listStartDate;
    if (completes) {
      // The last episode completes the entry, as the edit sheet does; a rewatch counts.
      status = ListEntryStatus.completed.malValue(isAnime: entry.isAnime);
      if (repeating) repeat = (detail?.repeat ?? 0) + 1;
      if (finish == null || finish.isEmpty) finish = today;
    } else if (entry.status == ListEntryStatus.planned && progress > 0) {
      status = ListEntryStatus.current.malValue(isAnime: entry.isAnime);
      if (start == null || start.isEmpty) start = today;
    }
    // No score: the shared row holds a rounded one, sending it would destroy 7.5 or 73.
    final saved = await _tracker.saveTracker(
      AccountType.anilist,
      entry.id.toString(),
      entry.category,
      SyncEntry(
        status: status,
        progress: progress,
        startDate: start == entry.listStartDate ? null : start,
        finishDate: finish,
        repeat: repeat,
      ),
      malId: entry.malId,
    );
    final newStatus = ListEntryStatus.fromMal(saved.status) ??
        (status == null ? entry.status : ListEntryStatus.fromMal(status));
    final stillRepeating = repeating && !completes;
    final updated = entry.copyWith(
      status: newStatus,
      progress: saved.progress ?? progress,
      repeating: stillRepeating,
      listStartDate: saved.startDate ?? start,
      listFinishDate: saved.finishDate ?? finish,
      updatedAt: _clock(),
    );
    lists.put(
      updated,
      detail: detail == null
          ? null
          : _stamped(AnilistListEntry(
              entryId: detail.entryId,
              mediaId: detail.mediaId,
              category: detail.category,
              status: stillRepeating ? 'REPEATING' : anilistStatusValueOf(newStatus, detail),
              scoreRaw: detail.scoreRaw,
              progress: updated.progress,
              progressVolumes: detail.progressVolumes,
              repeat: saved.repeat ?? repeat ?? detail.repeat,
              priority: detail.priority,
              private: detail.private,
              hiddenFromStatusLists: detail.hiddenFromStatusLists,
              notes: detail.notes,
              customLists: detail.customLists,
              advancedScores: detail.advancedScores,
              startedAt: updated.listStartDate,
              completedAt: updated.listFinishDate,
              createdAt: detail.createdAt,
              format: detail.format,
            )),
    );
    return updated;
  }

  /// AniList status of [status], [detail]'s own when the shared status did not change it.
  static String? anilistStatusValueOf(ListEntryStatus? status, AnilistListEntry detail) =>
      status == null ? detail.status : anilistStatusValue(status);

  String _today() {
    final d = _clock();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  // Selection ---------------------------------------------------------------

  /// The user's own AniList list: titles can be picked and changed at once.
  @override
  bool get selectable => true;

  /// The bulk edit sheet (status, score, priority, private, hidden), then one
  /// `UpdateMediaListEntries` for every picked entry.
  @override
  Future<void> bulkEdit(
    BuildContext context,
    List<ListEntryView> picked, {
    required void Function(ListEntryView old, ListEntryView saved) onSaved,
  }) async {
    if (picked.isEmpty) return;
    final category = picked.first.category;
    final options = lists.optionsOf(category) ?? const AnilistListOptions();
    final sheet = _bulkSheet ?? showAnilistBulkSheet;
    final input = await sheet(context, picked.length, category == 'anime', options);
    if (input == null || input.isEmpty || !context.mounted) return;
    final byId = {for (final e in picked) e.id: e};
    await runBulkWithProgress(
      context,
      total: picked.length,
      progressLabel: S.current.Alfb_Progress,
      work: (onProgress) async {
        try {
          final saved =
              await applyAnilistBulkEdit(this, category: category, entries: picked, input: input);
          for (final e in saved) {
            final old = byId[e.id];
            if (old != null) onSaved(old, e);
          }
          onProgress(picked.length);
          return BulkResult(saved.length, picked.length - saved.length);
        } catch (_) {
          // One request: nothing was saved; it is not sent again.
          return BulkResult(0, picked.length);
        }
      },
    );
  }

  /// Deletes every picked entry (AniList deletes one entry per request); a dead session
  /// stops at once, the rest counting as not removed.
  @override
  Future<void> bulkRemove(
    BuildContext context,
    List<ListEntryView> picked, {
    required void Function(ListEntryView removed) onRemoved,
  }) async {
    if (picked.isEmpty) return;
    if (!await confirmBulkRemove(context, picked.length, description: S.current.Alfb_Remove_Desc) ||
        !context.mounted) {
      return;
    }
    await runBulkWithProgress(
      context,
      total: picked.length,
      progressLabel: S.current.Alfb_Progress,
      work: (onProgress) async {
        var done = 0;
        var failed = 0;
        for (final e in picked) {
          final entryId = lists.detailOf(e.category, e.id)?.entryId ?? 0;
          try {
            if (entryId <= 0 || !await writer.delete(entryId)) {
              failed++;
            } else {
              lists.put(e, removed: true);
              onRemoved(e);
              done++;
            }
          } on AnilistSessionExpired {
            failed = picked.length - done;
            onProgress(picked.length);
            break;
          } catch (_) {
            failed++;
          }
          onProgress(done + failed);
        }
        return BulkResult(done, failed);
      },
    );
  }

  @override
  bool isSessionExpired(Object error) => error is AnilistSessionExpired;

  @override
  Future<void> signInAgain(BuildContext context) =>
      AppRoutes.signInAgain(context, AccountType.anilist);
}
