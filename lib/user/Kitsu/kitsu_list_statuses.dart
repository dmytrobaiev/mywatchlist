import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The Kitsu statuses every card shows, kept in the shared [ListStatusCache] under
/// [AccountType.kitsu]: the card corners read them without a request. Fed by every library page
/// read (`KitsuLibrary.page`), the list screen, and every write of the cards and the edit sheet.
abstract final class KitsuListStatuses {
  /// The cache entry of one Kitsu row (null when it has no status).
  static CachedListStatus? of(ListEntryView e) {
    final status = e.status;
    if (status == null) return null;
    return CachedListStatus(
      status: status.malValue(isAnime: e.isAnime),
      score: e.score,
      progress: e.progress,
      repeating: e.repeating,
    );
  }

  /// One page of the library of [category] just read (the entries of [status], or of every
  /// status when null). [whole] means the page holds all of them: titles gone from the list
  /// (or from that status) lose their status. [owner] ties the cache to the account: another
  /// account's statuses go first.
  static void putPage(
    List<ListEntryView> entries, {
    required String category,
    String? owner,
    ListEntryStatus? status,
    bool whole = false,
    ListStatusCache? cache,
  }) {
    final target = cache ?? ListStatusCache.instance;
    target.bindOwner(AccountType.kitsu, owner);
    final values = {
      for (final e in entries)
        if (of(e) case final CachedListStatus c) e.id: c,
    };
    if (whole) {
      target.replaceStatuses(
        values,
        statuses: status == null ? null : {status.malValue(isAnime: category != 'manga')},
        keepRepeating: status == ListEntryStatus.completed,
        category: category,
        tracker: AccountType.kitsu,
      );
    } else {
      target.putAll(values, category: category, tracker: AccountType.kitsu);
    }
  }

  /// One title saved just now: [status] null means it left the list.
  static void put(
    int id, {
    required String category,
    required ListEntryStatus? status,
    int score = 0,
    int progress = 0,
    bool repeating = false,
    ListStatusCache? cache,
  }) {
    final target = cache ?? ListStatusCache.instance;
    if (status == null) {
      target.remove(id, category: category, tracker: AccountType.kitsu);
      return;
    }
    target.put(
      id,
      CachedListStatus(
        status: status.malValue(isAnime: category != 'manga'),
        score: score,
        progress: progress,
        repeating: repeating,
      ),
      category: category,
      tracker: AccountType.kitsu,
    );
  }

  /// [id] left the list.
  static void remove(int id, String category, {ListStatusCache? cache}) =>
      (cache ?? ListStatusCache.instance).remove(id, category: category, tracker: AccountType.kitsu);
}
