import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_fallbacks.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_params.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_logic.dart';

/// Tenrai review page loader signature (replaceable in tests).
typedef TenraiReviewsLoader = Future<AnimeReviewsResponse> Function({
  required int id,
  required String category,
  required int page,
  required ReviewSort sort,
  List<TenraiReviewSentiment>? sentiments,
  List<TenraiReviewReaction>? reactions,
  TenraiReviewOrderBy? orderBy,
  TenraiTriState? preliminary,
  TenraiTriState? spoilers,
});

/// The pages of reviews of one title, for the detail section and the "view
/// all" screen.
///
/// Primary source is Tenrai (`/anime/{id}/reviews` & `/manga/{id}/reviews`,
/// with native server-side sort, multi-sentiment, reaction, preliminary, and
/// spoiler filters plus `last_visible_page`), falling back to MyAnimeList's
/// review pages ([JikanFallbacks.reviewsQuery]) and `jikan-edge`.
///
/// By default, `preliminary=true` and `spoilers=true` are sent so small or
/// currently-airing anime never miss reviews; toggling the `Preliminary` or
/// `Spoiler` chip narrows to `only`.
class ReviewsFeed extends ChangeNotifier {
  final int id;
  final String category;

  ReviewsFeed({
    required this.id,
    this.category = 'anime',
    Set<String> initialTags = const {},
  }) : _selectedTags = Set<String>.unmodifiable(initialTags);

  /// Tenrai review loader (tests may replace with a fake).
  static TenraiReviewsLoader tenraiLoader = _defaultTenraiLoader;

  /// Restores default loaders (tests).
  @visibleForTesting
  static void resetLoaders() => tenraiLoader = _defaultTenraiLoader;

  static Future<AnimeReviewsResponse> _defaultTenraiLoader({
    required int id,
    required String category,
    required int page,
    required ReviewSort sort,
    List<TenraiReviewSentiment>? sentiments,
    List<TenraiReviewReaction>? reactions,
    TenraiReviewOrderBy? orderBy,
    TenraiTriState? preliminary,
    TenraiTriState? spoilers,
  }) {
    final tenraiSort = switch (sort) {
      ReviewSort.helpful => TenraiReviewSort.mostHelpful,
      ReviewSort.newest => TenraiReviewSort.newest,
      ReviewSort.oldest => TenraiReviewSort.oldest,
    };
    if (category == 'manga') {
      return TenraiApi().getMangaReviews(
        id,
        sentiments: sentiments,
        reactions: reactions,
        orderBy: orderBy,
        preliminary: preliminary,
        spoilers: spoilers,
        sort: tenraiSort,
        page: page,
      );
    }
    return TenraiApi().getAnimeReviews(
      id,
      sentiments: sentiments,
      reactions: reactions,
      orderBy: orderBy,
      preliminary: preliminary,
      spoilers: spoilers,
      sort: tenraiSort,
      page: page,
    );
  }

  final List<AnimeReview> _reviews = [];
  final Set<String> _seen = {};
  bool _loading = false;
  bool _failed = false;
  bool _hasMore = true;
  bool _everLoaded = false;
  bool _hasLoadedOnce = false;
  int _page = 1;
  int _generation = 0;
  bool _disposed = false;
  ReviewSort _sort = ReviewSort.helpful;
  Set<String> _selectedTags;
  Map<int, int> _distribution = const {};

  /// Loaded reviews, in server-returned order.
  List<AnimeReview> get reviews => List.unmodifiable(_reviews);
  bool get loading => _loading;

  /// The first page failed.
  bool get failed => _failed;
  bool get hasMore => _hasMore;
  bool get isEmpty => _reviews.isEmpty;
  bool get everLoaded => _everLoaded;
  bool get hasLoadedOnce => _hasLoadedOnce;
  ReviewSort get sort => _sort;
  Set<String> get selectedTags => _selectedTags;

  /// Number of loaded reviews per score.
  Map<int, int> get distribution => _distribution;

  /// Every MAL-supported server tag/flag for filtering.
  List<String> get tags => malReviewAllTags;

  /// Updates the server-side sort and MAL tag/flag filters, reloading from page 1.
  Future<void> setQuery({ReviewSort? sort, Set<String>? tags}) {
    final nextSort = sort ?? _sort;
    final nextTags = tags != null ? Set<String>.unmodifiable(tags) : _selectedTags;
    if (nextSort == _sort && setEquals(nextTags, _selectedTags)) {
      return Future<void>.value();
    }
    _sort = nextSort;
    _selectedTags = nextTags;
    return start(reset: true);
  }

  /// Loads the first page (or everything again with [reset]).
  Future<void> start({bool reset = false}) {
    if (reset) {
      _generation++;
      _reviews.clear();
      _seen.clear();
      _page = 1;
      _hasMore = true;
      _loading = false;
      _failed = false;
      _distribution = const {};
    }
    return loadMore();
  }

  /// Loads the next page unless one is loading or none is left.
  Future<void> loadMore() async {
    if (_loading || !_hasMore || (_failed && _reviews.isNotEmpty)) return;
    final gen = _generation;
    _loading = true;
    _failed = false;
    _notify();
    try {
      final (page, hasMore) = await _fetchPage();
      if (_disposed || gen != _generation) return;
      final added = <AnimeReview>[];
      for (final r in page) {
        final key = r.malId != null
            ? 'id:${r.malId}'
            : '${r.user?.username ?? ''}|${r.date ?? ''}|${r.review?.length ?? 0}';
        if (_seen.add(key)) added.add(r);
      }
      _reviews.addAll(added);
      _hasLoadedOnce = true;
      if (added.isNotEmpty) _everLoaded = true;
      _hasMore = hasMore && added.isNotEmpty;
      _page++;
      _distribution = reviewScoreDistribution(_reviews);
    } catch (e) {
      debugPrint('Reviews of $category $id, page $_page failed: $e');
      if (_disposed || gen != _generation) return;
      if (_reviews.isEmpty) {
        _failed = true;
      } else {
        _hasMore = false;
      }
    }
    _loading = false;
    _notify();
  }

  /// Maps [_selectedTags] to native Tenrai query parameters.
  /// Unselected `preliminary` and `spoilers` default to [TenraiTriState.yes]
  /// (`true`) so small/airing titles never hide reviews; selecting them narrows
  /// to [TenraiTriState.only] (`only`).
  ({
    List<TenraiReviewSentiment> sentiments,
    List<TenraiReviewReaction> reactions,
    TenraiReviewOrderBy? orderBy,
    TenraiTriState preliminary,
    TenraiTriState spoilers,
  }) _tenraiFilterParams() {
    final sentiments = <TenraiReviewSentiment>[];
    final reactions = <TenraiReviewReaction>[];
    var preliminary = TenraiTriState.yes;
    var spoilers = TenraiTriState.yes;
    for (final raw in _selectedTags) {
      final norm = normalizeReviewTag(raw);
      switch (norm) {
        case 'Recommended':
          sentiments.add(TenraiReviewSentiment.recommended);
        case 'Mixed Feelings':
          sentiments.add(TenraiReviewSentiment.mixedFeelings);
        case 'Not Recommended':
          sentiments.add(TenraiReviewSentiment.notRecommended);
        case 'Well-written':
          reactions.add(TenraiReviewReaction.wellWritten);
        case 'Informative':
          reactions.add(TenraiReviewReaction.informative);
        case 'Funny':
          reactions.add(TenraiReviewReaction.funny);
        case 'Creative':
          reactions.add(TenraiReviewReaction.creative);
        case 'Preliminary':
          preliminary = TenraiTriState.only;
        case 'Spoiler':
          spoilers = TenraiTriState.only;
      }
    }
    TenraiReviewOrderBy? orderBy;
    if (reactions.length == 1 && _sort == ReviewSort.helpful) {
      orderBy = switch (reactions.single) {
        TenraiReviewReaction.wellWritten => TenraiReviewOrderBy.wellWritten,
        TenraiReviewReaction.informative => TenraiReviewOrderBy.informative,
        TenraiReviewReaction.funny => TenraiReviewOrderBy.funny,
        TenraiReviewReaction.creative => TenraiReviewOrderBy.creative,
        TenraiReviewReaction.nice => TenraiReviewOrderBy.nice,
        TenraiReviewReaction.loveIt => TenraiReviewOrderBy.loveIt,
        TenraiReviewReaction.confusing => TenraiReviewOrderBy.confusing,
      };
    }
    return (
      sentiments: sentiments,
      reactions: reactions,
      orderBy: orderBy,
      preliminary: preliminary,
      spoilers: spoilers,
    );
  }

  Future<(List<AnimeReview>, bool)> _fetchPage() async {
    final p = _tenraiFilterParams();
    try {
      return await _tenraiPage(
        sentiments: p.sentiments.isEmpty ? null : p.sentiments,
        reactions: p.reactions.isEmpty ? null : p.reactions,
        orderBy: p.orderBy,
        preliminary: p.preliminary,
        spoilers: p.spoilers,
      );
    } catch (e) {
      if (kDebugMode) debugPrint('Tenrai reviews failed, falling back to MAL HTML: $e');
      try {
        return await _mwlPage();
      } catch (_) {
        if (_selectedTags.isEmpty) return _jikanPage();
        rethrow;
      }
    }
  }

  Future<(List<AnimeReview>, bool)> _tenraiPage({
    List<TenraiReviewSentiment>? sentiments,
    List<TenraiReviewReaction>? reactions,
    TenraiReviewOrderBy? orderBy,
    TenraiTriState? preliminary,
    TenraiTriState? spoilers,
  }) async {
    final res = await tenraiLoader(
      id: id,
      category: category,
      page: _page,
      sort: _sort,
      sentiments: sentiments,
      reactions: reactions,
      orderBy: orderBy,
      preliminary: preliminary,
      spoilers: spoilers,
    );
    final hasNext = res.pagination.hasNextPage ??
        (res.pagination.lastVisiblePage != null &&
            _page < res.pagination.lastVisiblePage!);
    return (res.data, hasNext);
  }

  Future<(List<AnimeReview>, bool)> _jikanPage() async {
    final res = await JikanApi().getAnimeReviews(
      id,
      page: _page,
      preliminary: true,
      spoilers: true,
      category: category,
    );
    return (res.data, res.pagination.hasNextPage ?? false);
  }

  Future<(List<AnimeReview>, bool)> _mwlPage() async {
    final tagParams = malReviewQueryForTags(_selectedTags);
    final list = await JikanFallbacks.reviewsQuery(
      id,
      category,
      _page,
      sort: _sort.malParam,
      filterCheck: tagParams.filterCheck,
      preliminary: tagParams.preliminary,
      spoiler: tagParams.spoiler,
    );
    return (list, list.isNotEmpty);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
