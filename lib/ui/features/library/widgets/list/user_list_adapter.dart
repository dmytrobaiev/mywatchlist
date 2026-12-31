import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_look.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';

export 'package:mywatchlist/ui/features/library/widgets/list/list_entry_look.dart';

/// Status tabs in display order; null = "All".
const List<ListEntryStatus?> userListTabs = [
  null,
  ListEntryStatus.current,
  ListEntryStatus.completed,
  ListEntryStatus.onHold,
  ListEntryStatus.dropped,
  ListEntryStatus.planned,
];

/// One page of a user list.
class ListPage {
  final List<ListEntryView> entries;

  /// True when the tracker has more entries after this page.
  final bool hasMore;

  const ListPage(this.entries, {required this.hasMore});
}

/// Outcome of the edit sheet for one entry.
sealed class ListEditResult {
  const ListEditResult();
}

/// Nothing was saved.
class ListEditUnchanged extends ListEditResult {
  const ListEditUnchanged();
}

/// The entry was saved; [entry] is its new state.
///
/// When saved optimistically, [commit] resolves to the server-confirmed entry
/// (or throws on failure so the list can roll back to the previous state).
class ListEditUpdated extends ListEditResult {
  final ListEntryView entry;
  final Future<ListEntryView>? commit;
  const ListEditUpdated(this.entry, {this.commit});
}

/// The entry was removed from the list.
///
/// When removed optimistically, [commit] completes on server confirmation
/// (or throws on failure so the list can roll back the removal).
class ListEditRemoved extends ListEditResult {
  final Future<void>? commit;
  const ListEditRemoved({this.commit});
}

/// Everything the tracker-agnostic list widgets need from one tracker.
///
/// `MalUserListAdapter` is the MyAnimeList one; the AniList, Kitsu and Simkl
/// user list units implement the same class and reuse `UserListView`.
///
/// Each tracker is its own app: its wording and scores are hooks of [ListEntryLook]
/// (status labels, user and community scores, card badges), and [afterStep] lets it follow a
/// quick +1 with its own prompt.
abstract class UserListAdapter extends ListEntryLook {
  const UserListAdapter();

  AccountType get tracker;

  /// Signed-in username, used to bind the status cache to the account.
  String? get owner;

  /// Largest page [fetch] accepts.
  int get maxPageSize;

  /// Sort options of [category] (`anime` | `manga`), first = default.
  List<ListSortOption> sortOptions(String category);

  /// The tracker's own sort for [sortKey] in [direction], or null when the
  /// list must be loaded whole and sorted on the device.
  String? apiSort(String category, String sortKey, SortDirection direction);

  /// One page of the user's [category] list, [status] null = every status,
  /// sorted by [apiSort] (null = the tracker's default order).
  Future<ListPage> fetch({
    required String category,
    required ListEntryStatus? status,
    required int offset,
    required int limit,
    String? apiSort,
  });

  /// The tracker's own "last updated first" sort of the whole [category] list, or null when
  /// it has none ([changedSince] then cannot tell what changed).
  String? changesSort(String category) => null;

  /// The entries of the [category] list changed after [since] (the tracker's time), newest
  /// first: a few entries read with [changesSort] instead of the whole list. Null when the
  /// tracker cannot tell, a page failed or more than [maxChanges] changed: the tabs then read
  /// the list again. Entries removed from the list do not show here.
  Future<List<ListEntryView>?> changedSince(String category, DateTime since, {int maxChanges = 210}) async {
    final sort = changesSort(category);
    if (sort == null) return null;
    final changed = <ListEntryView>[];
    var offset = 0;
    // Most checks find nothing or one entry: a small first page.
    var limit = 10;
    try {
      while (true) {
        final page = await fetch(category: category, status: null, offset: offset, limit: limit, apiSort: sort);
        for (final e in page.entries) {
          final at = e.updatedAt;
          if (at == null) return null;
          if (!at.isAfter(since)) return changed;
          changed.add(e);
        }
        if (!page.hasMore || page.entries.isEmpty) return changed;
        if (changed.length >= maxChanges) return null;
        offset += page.entries.length;
        limit = 100;
      }
    } catch (_) {
      return null;
    }
  }

  /// The status tabs of [category] in display order, null = "All". Every status by default.
  List<ListEntryStatus?> statusTabs(String category) => userListTabs;

  /// Entries per status as the tracker's profile counts them, or null when
  /// unknown (the tabs then show the loaded counts).
  Future<Map<ListEntryStatus, int>?> statusCounts(String category);

  /// Opens the detail page of [entry].
  void open(BuildContext context, ListEntryView entry);

  /// Opens the edit sheet of [entry] and reports what was saved.
  Future<ListEditResult> edit(BuildContext context, ListEntryView entry);

  /// Whether this tracker's entries carry the episode length
  /// ([ListEntryView.episodeSeconds]), so the anime list shows its "time left / watched" line.
  ///
  /// Off by default: an adapter whose entries carry the length opts in.
  bool get fillsEpisodeLength => false;

  /// Whether the quick +1 / -1 buttons can change [entry].
  bool canStep(ListEntryView entry) => false;

  /// Adds [delta] episodes (chapters) to [entry] and returns the saved entry.
  /// Reaching the total completes it, as the edit sheet does.
  Future<ListEntryView> step(ListEntryView entry, int delta) =>
      throw UnsupportedError('step');

  /// Called once a quick +1 / -1 saved [saved] (it was [before]), with the list's [context],
  /// so the tracker can follow up on the viewer's tap (Kitsu asks for a rating after the last
  /// episode). Returns the entry after any further write, null when nothing changed.
  Future<ListEntryView?> afterStep(
    BuildContext context,
    ListEntryView saved, {
    required ListEntryView before,
  }) async =>
      null;

  /// True when [error] means the session is dead (show "sign in again").
  bool isSessionExpired(Object error) => false;

  /// Restarts the sign-in flow after [isSessionExpired].
  Future<void> signInAgain(BuildContext context);
}
