import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_models.dart';

String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));

double? _double(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

DateTime? _date(Object? v) {
  final t = _text(v);
  return t == null ? null : DateTime.tryParse(t);
}

List<Map<Object?, Object?>> _maps(Object? v) => v is List ? [for (final e in v) if (e is Map) e] : const [];

/// A positive TMDB vote average, else null (TMDB writes 0 for "nobody voted").
double? _vote(Object? v) {
  final d = _double(v);
  return d == null || d <= 0 ? null : d;
}

/// A season (`season_number`) and episode (`episode_number`) pair.
typedef SimklTmdbEpisodeRef = ({int season, int number});

SimklTmdbEpisodeRef? _ref(Object? v) {
  if (v is! Map) return null;
  final s = _int(v['season_number']);
  final n = _int(v['episode_number']);
  return s == null || n == null ? null : (season: s, number: n);
}

/// One season of a show, as `/tmdb/tv/{id}` lists it in `seasons[]`.
@immutable
class SimklTmdbSeasonSummary {
  final int number;
  final String name;
  final String? overview;
  final String? posterPath;
  final DateTime? airDate;
  final int episodeCount;
  final double? voteAverage;

  const SimklTmdbSeasonSummary({
    required this.number,
    required this.name,
    this.overview,
    this.posterPath,
    this.airDate,
    this.episodeCount = 0,
    this.voteAverage,
  });

  bool get isSpecials => number == 0;

  String? get posterUrl => SimklTmdbImages.small(posterPath);

  static SimklTmdbSeasonSummary? fromJson(Object? json) {
    if (json is! Map) return null;
    final number = _int(json['season_number']);
    if (number == null || number < 0) return null;
    return SimklTmdbSeasonSummary(
      number: number,
      name: _text(json['name']) ?? '',
      overview: _text(json['overview']),
      posterPath: _text(json['poster_path']),
      airDate: _date(json['air_date']),
      episodeCount: _int(json['episode_count']) ?? 0,
      voteAverage: _vote(json['vote_average']),
    );
  }
}

/// Puts the seasons in order, the specials (season 0) last.
List<SimklTmdbSeasonSummary> sortSeasons(Iterable<SimklTmdbSeasonSummary> seasons) {
  int key(SimklTmdbSeasonSummary s) => s.isSpecials ? 1 << 30 : s.number;
  return [...seasons]..sort((a, b) => key(a).compareTo(key(b)));
}

/// What the season screens need of `/tmdb/tv/{id}`: the seasons, the show's IMDb id, the last
/// aired and the next episode.
@immutable
class SimklTmdbShowSeasons {
  final int id;
  final String name;
  final String? posterPath;

  /// In order, specials last ([sortSeasons]).
  final List<SimklTmdbSeasonSummary> seasons;
  final String? imdbId;
  final SimklTmdbEpisodeRef? lastAired;
  final SimklTmdbEpisodeRef? nextToAir;

  const SimklTmdbShowSeasons({
    required this.id,
    required this.name,
    this.posterPath,
    this.seasons = const [],
    this.imdbId,
    this.lastAired,
    this.nextToAir,
  });

  /// The seasons other than the specials.
  int get regularSeasonCount => seasons.where((s) => !s.isSpecials).length;

  /// The season airing now or last aired: the one of the last aired episode, else the last
  /// regular season with an air date in the past.
  int? get currentSeason {
    final last = lastAired?.season;
    if (last != null && last > 0) return last;
    final now = DateTime.now();
    final aired = seasons.where((s) => !s.isSpecials && s.airDate != null && !s.airDate!.isAfter(now));
    return aired.isEmpty ? null : aired.last.number;
  }

  SimklTmdbSeasonSummary? season(int number) => seasons.where((s) => s.number == number).firstOrNull;

  static SimklTmdbShowSeasons? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = _int(json['id']);
    if (id == null) return null;
    final ids = json['external_ids'];
    return SimklTmdbShowSeasons(
      id: id,
      name: _text(json['name']) ?? _text(json['original_name']) ?? '',
      posterPath: _text(json['poster_path']),
      seasons: sortSeasons(_maps(json['seasons']).map(SimklTmdbSeasonSummary.fromJson).whereType<SimklTmdbSeasonSummary>()),
      imdbId: ids is Map ? _text(ids['imdb_id']) : null,
      lastAired: _ref(json['last_episode_to_air']),
      nextToAir: _ref(json['next_episode_to_air']),
    );
  }
}

/// One episode of `/tmdb/tv/{id}/season/{n}` (`episodes[]`), with its guest stars and crew.
@immutable
class SimklTmdbEpisode {
  final int season;
  final int number;
  final String name;
  final String? overview;
  final String? stillPath;
  final DateTime? airDate;
  final int? runtime;
  final double? voteAverage;
  final int voteCount;

  /// `standard`, `finale`, `mid_season`.
  final String? type;
  final List<SimklTmdbCastMember> guestStars;
  final List<SimklTmdbCrewMember> crew;

  const SimklTmdbEpisode({
    required this.season,
    required this.number,
    required this.name,
    this.overview,
    this.stillPath,
    this.airDate,
    this.runtime,
    this.voteAverage,
    this.voteCount = 0,
    this.type,
    this.guestStars = const [],
    this.crew = const [],
  });

  String? get stillUrl => SimklTmdbImages.url(stillPath, 'w300');

  String? get stillLargeUrl => SimklTmdbImages.url(stillPath, 'w780');

  bool get isFinale => type == 'finale';

  /// Aired when its date is today or earlier (no date: not yet).
  bool airedBy(DateTime now) => airDate != null && !airDate!.isAfter(now);

  List<SimklTmdbCrewMember> _withJob(bool Function(String job) test) => [
        for (final c in crew)
          if (c.jobs.any(test)) c,
      ];

  List<SimklTmdbCrewMember> get directors => _withJob((j) => j == 'Director');

  List<SimklTmdbCrewMember> get writers =>
      _withJob((j) => j == 'Writer' || j == 'Screenplay' || j == 'Teleplay' || j == 'Story');

  /// TMDB's page of the episode.
  String tmdbUrl(int tvId) => 'https://www.themoviedb.org/tv/$tvId/season/$season/episode/$number';

  static SimklTmdbEpisode? fromJson(Object? json, {int? season}) {
    if (json is! Map) return null;
    final number = _int(json['episode_number']);
    final s = _int(json['season_number']) ?? season;
    if (number == null || s == null) return null;
    return SimklTmdbEpisode(
      season: s,
      number: number,
      name: _text(json['name']) ?? '',
      overview: _text(json['overview']),
      stillPath: _text(json['still_path']),
      airDate: _date(json['air_date']),
      runtime: _int(json['runtime']),
      voteAverage: _vote(json['vote_average']),
      voteCount: _int(json['vote_count']) ?? 0,
      type: _text(json['episode_type']),
      guestStars: _people(json['guest_stars'], SimklTmdbCastMember.fromJson),
      crew: _crew(json['crew']),
    );
  }
}

List<T> _people<T extends Object>(Object? raw, T? Function(Object?) parse) {
  final seen = <Object>{};
  return [
    for (final m in _maps(raw))
      if (parse(m) case final p? when seen.add(m['id'] ?? p)) p,
  ];
}

/// The crew of an episode, one entry per person (their jobs merged).
List<SimklTmdbCrewMember> _crew(Object? raw) {
  final byId = <int, SimklTmdbCrewMember>{};
  for (final m in _maps(raw)) {
    final c = SimklTmdbCrewMember.fromJson(m);
    if (c == null) continue;
    final prev = byId[c.id];
    byId[c.id] = prev == null
        ? c
        : SimklTmdbCrewMember(
            id: prev.id,
            name: prev.name,
            department: prev.department,
            jobs: [...prev.jobs, for (final j in c.jobs) if (!prev.jobs.contains(j)) j],
            profilePath: prev.profilePath ?? c.profilePath,
          );
  }
  return byId.values.toList();
}

/// `/tmdb/tv/{id}/season/{n}`: the season, its episodes, its posters and its cast.
@immutable
class SimklTmdbSeason {
  final int number;
  final String name;
  final String? overview;
  final String? posterPath;
  final DateTime? airDate;
  final double? voteAverage;
  final List<SimklTmdbEpisode> episodes;

  /// `images.posters[].file_path`, the main poster first.
  final List<String> posters;
  final SimklTmdbCredits credits;

  const SimklTmdbSeason({
    required this.number,
    required this.name,
    this.overview,
    this.posterPath,
    this.airDate,
    this.voteAverage,
    this.episodes = const [],
    this.posters = const [],
    this.credits = const SimklTmdbCredits(),
  });

  bool get isSpecials => number == 0;

  String? get posterUrl => SimklTmdbImages.small(posterPath);

  String? get posterLargeUrl => SimklTmdbImages.large(posterPath);

  /// The season's air date, else its first episode's.
  DateTime? get firstAired => airDate ?? episodes.map((e) => e.airDate).whereType<DateTime>().firstOrNull;

  /// The average of the rated episodes when TMDB has no season score.
  double? get rating {
    if (voteAverage != null) return voteAverage;
    final rated = [for (final e in episodes) if (e.voteAverage != null) e.voteAverage!];
    return rated.isEmpty ? null : rated.reduce((a, b) => a + b) / rated.length;
  }

  static SimklTmdbSeason? fromJson(Object? json) {
    if (json is! Map) return null;
    final number = _int(json['season_number']);
    if (number == null) return null;
    final poster = _text(json['poster_path']);
    final images = json['images'];
    final posters = <String>[
      if (poster != null) poster,
      if (images is Map)
        for (final p in _maps(images['posters']))
          if (_text(p['file_path']) case final f? when f != poster) f,
    ];
    final episodes = [
      for (final e in _maps(json['episodes']))
        if (SimklTmdbEpisode.fromJson(e, season: number) case final ep?) ep,
    ]..sort((a, b) => a.number.compareTo(b.number));
    return SimklTmdbSeason(
      number: number,
      name: _text(json['name']) ?? '',
      overview: _text(json['overview']),
      posterPath: poster,
      airDate: _date(json['air_date']),
      voteAverage: _vote(json['vote_average']),
      episodes: episodes,
      posters: posters,
      credits: json['credits'] is Map ? SimklTmdbCredits.fromJson(json['credits']) : const SimklTmdbCredits(),
    );
  }
}
