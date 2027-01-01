import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart' show KitsuLibrary;
import 'package:mywatchlist/services/api/Kitsu/kitsu_media_detail.dart';
import 'package:mywatchlist/user/Kitsu/kitsu_list_statuses.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;

/// [e] as Kitsu's `myLibraryEntry` object (the fields of [KitsuGraphql.myEntryFields]), to keep
/// an entry written from the page like one read from Kitsu.
Map<String, dynamic> kitsuEntryJson(KitsuMyEntry e) => {
      'id': e.id,
      'status': kitsuGraphqlStatus(e.status),
      'progress': e.progress,
      'rating': e.rating,
      'reconsumeCount': e.reconsumeCount,
      'reconsuming': e.reconsuming,
      'private': e.private,
      'notes': e.notes,
      'startedAt': e.startedAt?.toUtc().toIso8601String(),
      'finishedAt': e.finishedAt?.toUtc().toIso8601String(),
      if (e.nextUnit case final u?)
        'nextUnit': {
          'id': u.id,
          'number': u.number,
          if (u.title != null) 'titles': {'canonical': u.title},
        },
    };

/// The signed-in user's side of the Kitsu title page: their library entry and their
/// favourite, read through [KitsuMediaDetailService] (kept 30 minutes in memory and on the
/// device, the entry usually coming with the title's own request) and written through
/// [KitsuMyLibrary] on the user's tap. Every entry read or written also goes to the status
/// the title cards show ([KitsuListStatuses]).
class KitsuDetailMine {
  KitsuDetailMine({
    required this.service,
    required this.library,
    required this.user,
    ListStatusCache? statuses,
  }) : _statuses = statuses;

  final KitsuMediaDetailService service;
  final KitsuMyLibrary library;

  /// The signed-in username; null signed out (nothing is read).
  final String? user;
  final ListStatusCache? _statuses;

  ListStatusCache get statuses => _statuses ?? ListStatusCache.instance;

  /// [data] with the user's side kept for [d], read nothing.
  KitsuDetailData peek(KitsuDetailData data, KitsuMediaDetail d) {
    var out = data;
    final ratings = service.peekRatings(d.kind, d.id);
    if (ratings != null) out = out.copyWith(ratings: ratings);
    final u = user;
    if (u == null) return out;
    final mine = service.peekMine(u, d.kind, d.id);
    if (mine != null) out = out.copyWith(entry: KitsuMyEntry.parse(mine.entry), entryKnown: true);
    final fav = service.peekFavourite(u, d.kind, d.id);
    if (fav != null) out = out.copyWith(favouriteId: fav.id, favouriteKnown: true);
    return out;
  }

  /// The user's entry of [d] (`value` null = not in the library), null signed out or on a
  /// failure. A kept entry (read before [since]) that the list no longer agrees with (an edit
  /// made elsewhere) is read again.
  Future<({KitsuMyEntry? value})?> entry(KitsuMediaDetail d, {required DateTime since}) async {
    final u = user;
    if (u == null) return null;
    try {
      var mine = await service.mine(u, d.kind, d.id);
      var entry = KitsuMyEntry.parse(mine.entry);
      if (!service.mineSetSince(u, d.kind, d.id, since) && !_agrees(d, entry)) {
        mine = await service.mine(u, d.kind, d.id, force: true);
        entry = KitsuMyEntry.parse(mine.entry);
      }
      _remember(d, entry);
      return (value: entry);
    } catch (_) {
      return null;
    }
  }

  /// Whether the kept [entry] matches what the list knows of the title.
  bool _agrees(KitsuMediaDetail d, KitsuMyEntry? entry) {
    final id = int.tryParse(d.id);
    if (id == null) return true;
    final category = d.kind.path;
    final listed = statuses.entryOf(id, category: category, tracker: AccountType.kitsu);
    if (listed == null) {
      return entry == null || !statuses.isRemoved(id, category: category, tracker: AccountType.kitsu);
    }
    if (entry == null) return false;
    return listed.status == entry.status.malValue(isAnime: d.isAnime) && listed.progress == entry.progress;
  }

  void _remember(KitsuMediaDetail d, KitsuMyEntry? entry) {
    final id = int.tryParse(d.id);
    if (id == null) return;
    KitsuListStatuses.put(
      id,
      category: d.kind.path,
      status: entry?.status,
      score: entry?.isRated ?? false ? KitsuLibrary.scoreOfTwenty(entry!.rating!) : 0,
      progress: entry?.progress ?? 0,
      repeating: entry?.reconsuming ?? false,
      cache: statuses,
    );
  }

  /// Keeps [entry] (null = removed), written just now, as the user's entry of [d].
  void keepEntry(KitsuMediaDetail d, KitsuMyEntry? entry) {
    final u = user;
    if (u == null) return;
    service.keepMine(u, d.kind, d.id, entry == null ? null : kitsuEntryJson(entry));
    _remember(d, entry);
  }

  /// Whether [d] is one of the user's favourites; null signed out or on a failure.
  Future<KitsuFavouriteMark?> favourite(KitsuMediaDetail d, {bool force = false}) async {
    final u = user;
    if (u == null) return null;
    try {
      return await service.favourite(u, d.kind, d.id, force: force, lookup: () => library.favouriteOf(d.kind, d.id));
    } catch (_) {
      return null;
    }
  }

  /// Adds [d] to the favourites ([current] null) or removes favourite [current]; returns the
  /// new favourite's id (null once removed). Throws when Kitsu refuses.
  Future<String?> toggleFavourite(KitsuMediaDetail d, String? current) async {
    final u = user;
    if (u == null) return current;
    String? id;
    if (current == null) {
      id = await library.addFavourite(d.kind, d.id);
    } else {
      await library.removeFavourite(current);
    }
    service.keepFavourite(u, d.kind, d.id, id);
    return id;
  }

  /// Sets the progress of [e] to [number]; reaching the total completes it, a first episode
  /// starts a planned title. Throws when Kitsu refuses.
  Future<KitsuMyEntry> setProgress(KitsuMediaDetail d, KitsuMyEntry e, int number) {
    final total = d.total;
    final done = total > 0 && number >= total;
    return library.update(
      e.id,
      progress: total > 0 ? number.clamp(0, total) : number,
      status: done
          ? ListEntryStatus.completed
          : (e.status == ListEntryStatus.planned && number > 0 ? ListEntryStatus.current : null),
    );
  }

  /// Rates [e] (`ratingTwenty`). Throws when Kitsu refuses.
  Future<KitsuMyEntry> setRating(KitsuMediaDetail d, KitsuMyEntry e, int twenty) => library.update(e.id, rating: twenty);
}
