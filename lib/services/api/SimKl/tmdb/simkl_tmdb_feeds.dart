import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_models.dart';

/// The TMDB lists the metadata API serves (`/tmdb/list/{api}?page=&lang=`): trending, popular,
/// top rated, in theatres, upcoming, on the air. No other list exists on the server.
enum SimklTmdbFeed {
  trendingAllDay('trending_all_day', null),
  trendingAllWeek('trending_all_week', null),
  trendingMovieDay('trending_movie_day', SimklTmdbItemType.movie),
  trendingMovieWeek('trending_movie_week', SimklTmdbItemType.movie),
  trendingTvDay('trending_tv_day', SimklTmdbItemType.tv),
  trendingTvWeek('trending_tv_week', SimklTmdbItemType.tv),
  trendingPersonDay('trending_person_day', SimklTmdbItemType.person),
  trendingPersonWeek('trending_person_week', SimklTmdbItemType.person),
  popularMovie('popular_movie', SimklTmdbItemType.movie),
  popularTv('popular_tv', SimklTmdbItemType.tv),
  popularPerson('popular_person', SimklTmdbItemType.person),
  topRatedMovie('top_rated_movie', SimklTmdbItemType.movie),
  topRatedTv('top_rated_tv', SimklTmdbItemType.tv),
  nowPlayingMovie('now_playing_movie', SimklTmdbItemType.movie),
  upcomingMovie('upcoming_movie', SimklTmdbItemType.movie),
  onTheAirTv('on_the_air_tv', SimklTmdbItemType.tv),
  airingTodayTv('airing_today_tv', SimklTmdbItemType.tv);

  const SimklTmdbFeed(this.api, this.type);

  /// The name in the route (`/tmdb/list/{api}`).
  final String api;

  /// What the list holds; null for the mixed trending lists (movies, shows and people).
  final SimklTmdbItemType? type;

  bool get isPeople => type == SimklTmdbItemType.person;

  static SimklTmdbFeed? byApi(String? api) {
    for (final f in values) {
      if (f.api == api) return f;
    }
    return null;
  }
}

/// What one entry of a TMDB list is.
enum SimklTmdbItemType {
  movie,
  tv,
  person;

  static SimklTmdbItemType? of(Object? v) => switch (v) {
        'movie' => movie,
        'tv' => tv,
        'person' => person,
        _ => null,
      };
}

String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));

double? _double(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

DateTime? _date(Object? v) {
  final t = _text(v);
  return t == null ? null : DateTime.tryParse(t);
}

/// A title a person is known for (`known_for[]` of a person entry).
@immutable
class SimklTmdbKnownFor {
  final int id;
  final SimklTmdbMediaType mediaType;
  final String title;
  final String? posterPath;

  const SimklTmdbKnownFor({required this.id, required this.mediaType, required this.title, this.posterPath});

  bool get isTv => mediaType == SimklTmdbMediaType.tv;

  static SimklTmdbKnownFor? fromJson(Map<Object?, Object?> m) {
    final id = _int(m['id']);
    final type = SimklTmdbMediaType.of(m['media_type']);
    final title = _text(m['title']) ?? _text(m['name']);
    if (id == null || type == null || title == null) return null;
    return SimklTmdbKnownFor(id: id, mediaType: type, title: title, posterPath: _text(m['poster_path']));
  }
}

/// One entry of a TMDB list or of the people search: a movie, a show or a person.
@immutable
class SimklTmdbListItem {
  final int id;
  final SimklTmdbItemType type;

  /// The title of a movie or show, the name of a person.
  final String title;
  final String? originalTitle;

  /// The poster of a movie or show, the profile picture of a person.
  final String? picturePath;
  final String? backdropPath;
  final String? overview;

  /// Release date of a movie, first air date of a show; null for a person.
  final DateTime? date;
  final double? voteAverage;
  final int voteCount;
  final double popularity;
  final List<int> genreIds;

  /// A person's department (`Acting`, `Directing`…).
  final String? knownForDepartment;

  /// The titles a person is known for.
  final List<SimklTmdbKnownFor> knownFor;

  const SimklTmdbListItem({
    required this.id,
    required this.type,
    required this.title,
    this.originalTitle,
    this.picturePath,
    this.backdropPath,
    this.overview,
    this.date,
    this.voteAverage,
    this.voteCount = 0,
    this.popularity = 0,
    this.genreIds = const [],
    this.knownForDepartment,
    this.knownFor = const [],
  });

  bool get isPerson => type == SimklTmdbItemType.person;
  bool get isTv => type == SimklTmdbItemType.tv;
  int? get year => date?.year;

  /// Card picture (w185).
  String? get pictureUrl => SimklTmdbImages.small(picturePath);

  /// A person's known-for titles as one line ("Fight Club, Se7en").
  String get knownForLine => knownFor.map((k) => k.title).join(', ');

  /// [fallbackType] is the list's type, for the lists whose entries have no `media_type`.
  static SimklTmdbListItem? fromJson(Map<Object?, Object?> m, {SimklTmdbItemType? fallbackType}) {
    final id = _int(m['id']);
    final type = SimklTmdbItemType.of(m['media_type']) ?? fallbackType;
    final title = _text(m['title']) ?? _text(m['name']);
    if (id == null || type == null || title == null || m['adult'] == true) return null;
    final genres = m['genre_ids'];
    final known = m['known_for'];
    return SimklTmdbListItem(
      id: id,
      type: type,
      title: title,
      originalTitle: _text(m['original_title']) ?? _text(m['original_name']),
      picturePath: type == SimklTmdbItemType.person ? _text(m['profile_path']) : _text(m['poster_path']),
      backdropPath: _text(m['backdrop_path']),
      overview: _text(m['overview']),
      date: _date(m['release_date']) ?? _date(m['first_air_date']),
      voteAverage: _double(m['vote_average']),
      voteCount: _int(m['vote_count']) ?? 0,
      popularity: _double(m['popularity']) ?? 0,
      genreIds: genres is List
          ? [
              for (final g in genres)
                if (_int(g) case final i?) i
            ]
          : const [],
      knownForDepartment: _text(m['known_for_department']),
      knownFor: known is List
          ? [
              for (final k in known)
                if (k is Map)
                  if (SimklTmdbKnownFor.fromJson(k) case final f?) f
            ]
          : const [],
    );
  }
}

/// One page of a TMDB list: `{page, total_pages, total_results, results}`.
@immutable
class SimklTmdbPage {
  final int page;
  final int totalPages;
  final int totalResults;
  final List<SimklTmdbListItem> items;

  const SimklTmdbPage({required this.page, required this.totalPages, required this.totalResults, required this.items});

  static const SimklTmdbPage empty = SimklTmdbPage(page: 1, totalPages: 0, totalResults: 0, items: []);

  bool get hasMore => page < totalPages;

  static SimklTmdbPage? fromJson(Map<Object?, Object?>? m, {SimklTmdbItemType? fallbackType}) {
    if (m == null) return null;
    final results = m['results'];
    return SimklTmdbPage(
      page: _int(m['page']) ?? 1,
      totalPages: _int(m['total_pages']) ?? 0,
      totalResults: _int(m['total_results']) ?? 0,
      items: results is List
          ? [
              for (final r in results)
                if (r is Map)
                  if (SimklTmdbListItem.fromJson(r, fallbackType: fallbackType) case final item?) item,
            ]
          : const [],
    );
  }
}
