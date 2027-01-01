import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The user's watched progress of one Simkl title, read against TMDB's seasons and episodes.
///
/// Simkl keeps one number per title, `progress`: the regular episodes watched, in order.
///
/// - **TV show**: Simkl numbers episodes per season, like TMDB (both follow TVDB for most
///   shows). TMDB's `S{s}E{n}` is the episode `(s, n)` of `/tv/episodes/{id}`; its place in
///   Simkl's watch order ([regularEpisodes], seasons one after the other, specials left out)
///   is the progress it takes. It is watched when that place is at most `progress`, and
///   marking it watched sets the progress to that place ([SimklListService.setProgress], which
///   adds every episode before it to the history, as the title page does).
/// - **Anime**: Simkl numbers the episodes of an entry from 1, while TMDB usually groups the
///   cours of a franchise as seasons of one show. Episode `n` of TMDB season [animeSeason] is
///   Simkl's episode `n`; other seasons are not mapped (no marks). [animeSeason] defaults to 1
///   when the TMDB show has a single regular season. Marking is not offered: which Simkl entry
///   a TMDB season belongs to is not known here.
/// - **Specials** (season 0) are never marked: Simkl's progress does not count them.
class SimklSeasonWatch extends ChangeNotifier {
  SimklSeasonWatch({
    required this.simklId,
    required this.kind,
    SimklListService? lists,
    SimklDetailService? details,
    bool Function()? signedIn,
    this.animeSeason,
  })  : _lists = lists,
        _details = details,
        _signedIn = signedIn ?? (() => UserSimklV2.instance.getStatus() == AuthStatus.AUTHENTICATED);

  final int simklId;
  final SimklKind kind;

  /// Anime: the TMDB season this Simkl entry is (null: none known).
  int? animeSeason;

  final SimklListService? _lists;
  final SimklDetailService? _details;
  final bool Function() _signedIn;

  SimklListService get lists => _lists ?? SimklListService.of(kind);
  SimklDetailService get details => _details ?? SimklDetailService.instance;

  ListEntryView? _entry;
  List<SimklEpisode> _order = const [];
  bool _loaded = false;
  bool _busy = false;

  /// The list entry of the title, null when it is not on the user's list (or signed out).
  ListEntryView? get entry => _entry;

  /// Whether the list was read (marks can be shown).
  bool get loaded => _loaded;

  /// A write is running.
  bool get busy => _busy;

  /// Reads the user's entry and, for a show, Simkl's episodes. Failures leave no marks.
  Future<void> load({bool force = false}) async {
    if (!_signedIn() || !kind.hasEpisodes) {
      _loaded = true;
      notifyListeners();
      return;
    }
    try {
      final list = await lists.entries(force: force);
      _entry = list.where((e) => e.id == simklId).firstOrNull;
      if (_entry != null && kind == SimklKind.tv) {
        _order = regularEpisodes(await details.episodes(simklId, kind: kind));
      }
    } catch (e) {
      if (kDebugMode) debugPrint('SimklSeasonWatch($simklId): $e');
    }
    _loaded = true;
    notifyListeners();
  }

  /// Sets the state directly (tests, or a caller that already holds it).
  @visibleForTesting
  void seed({ListEntryView? entry, List<SimklEpisode> episodes = const []}) {
    _entry = entry;
    _order = regularEpisodes(episodes);
    _loaded = true;
    notifyListeners();
  }

  /// Where TMDB's episode [number] of [season] sits in Simkl's watch order (1 = first), null
  /// when it is not mapped.
  int? orderOf(int season, int number) {
    if (season <= 0 || number <= 0) return null;
    switch (kind) {
      case SimklKind.tv:
        final i = _order.indexWhere((e) => (e.season ?? 1) == season && e.number == number);
        return i < 0 ? null : i + 1;
      case SimklKind.anime:
        return animeSeason == season ? number : null;
      case SimklKind.movie:
        return null;
    }
  }

  /// Whether the user has watched it (false when it is not on the list or not mapped).
  bool isWatched(int season, int number) {
    final e = _entry;
    final order = orderOf(season, number);
    if (e == null || e.status == null || order == null) return false;
    return order <= e.progress;
  }

  /// Whether it is the next episode to watch of a title being watched.
  bool isNext(int season, int number) {
    final e = _entry;
    final order = orderOf(season, number);
    if (e == null || e.status == null || order == null) return false;
    return order == e.progress + 1;
  }

  /// Whether the sheet can mark it: a show on the list with the episode mapped.
  bool canMark(int season, int number) =>
      kind == SimklKind.tv && _entry?.status != null && orderOf(season, number) != null;

  /// Watched episodes of TMDB season [season] out of [count] (null when unmapped).
  int? watchedIn(int season, int count) {
    final e = _entry;
    if (e == null || e.status == null || season <= 0) return null;
    if (orderOf(season, 1) == null) return null;
    var n = 0;
    for (var i = 1; i <= count; i++) {
      if (isWatched(season, i)) n++;
    }
    return n;
  }

  /// Marks the episode watched (progress up to it) or, when it is, unwatched (progress to the
  /// one before it). Throws when Simkl refuses.
  Future<void> toggle(int season, int number) async {
    final e = _entry;
    final order = orderOf(season, number);
    if (e == null || order == null || !canMark(season, number) || _busy) return;
    _busy = true;
    notifyListeners();
    try {
      _entry = await lists.setProgress(e, isWatched(season, number) ? order - 1 : order);
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
