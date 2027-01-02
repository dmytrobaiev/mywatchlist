import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_models.dart';

// The TMDB movie or show of a Simkl title, read from the metadata API's bundle
// (`/tmdb/movie/{id}` or `/tmdb/tv/{id}`: TMDB's object with its `append_to_response` parts).

String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));

double? _double(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

DateTime? _date(Object? v) {
  final t = _text(v);
  return t == null ? null : DateTime.tryParse(t);
}

List<Map<Object?, Object?>> _maps(Object? v) =>
    v is List ? [for (final e in v) if (e is Map) e] : const [];

Map<Object?, Object?> _map(Object? v) => v is Map ? v : const {};

/// The `results` list of an appended block (`videos.results`, `reviews.results`...).
List<Map<Object?, Object?>> _results(Object? block, [String key = 'results']) => _maps(_map(block)[key]);

List<String> _names(Object? v, [String key = 'name']) =>
    [for (final m in _maps(v)) if (_text(m[key]) case final n?) n];

// Derived lists of a title, computed once per parsed title (it is immutable).
final _orderedSeasons = Expando<List<SimklTmdbSeasonSummary>>();
final _posterUrls = Expando<List<String>>();
final _pictures = Expando<({List<String> thumbs, List<String> originals})>();
final _tagSeparator = RegExp('[-_]');

/// Which TMDB entry a Simkl title points to: its `ids.tmdb`, a movie for a Simkl movie (or an
/// anime of type movie), else a show. Null without a TMDB id.
@immutable
class SimklTmdbTarget {
  final int id;
  final bool isTv;

  const SimklTmdbTarget(this.id, {required this.isTv});

  /// [externalIds] are the Simkl record's ids; [movie] is true for a movie or an anime movie.
  static SimklTmdbTarget? of(Map<String, String> externalIds, {required bool movie}) {
    final id = int.tryParse(externalIds['tmdb']?.trim() ?? '');
    if (id == null || id <= 0) return null;
    return SimklTmdbTarget(id, isTv: !movie);
  }

  String get path => isTv ? '/tmdb/tv/$id' : '/tmdb/movie/$id';

  String get pageUrl => 'https://www.themoviedb.org/${isTv ? 'tv' : 'movie'}/$id';

  @override
  bool operator ==(Object other) => other is SimklTmdbTarget && other.id == id && other.isTv == isTv;

  @override
  int get hashCode => Object.hash(id, isTv);
}

/// One picture of `images.posters`, `images.backdrops` or `images.logos`.
@immutable
class SimklTmdbImage {
  final String filePath;
  final String? language;
  final int? width;
  final int? height;

  const SimklTmdbImage(this.filePath, {this.language, this.width, this.height});

  double? get aspectRatio => width != null && height != null && height! > 0 ? width! / height! : null;

  static final _svg = RegExp(r'\.svg$', caseSensitive: false);

  /// TMDB serves SVG logos as PNG under the same name (Flutter cannot draw SVG).
  String get _drawable => filePath.replaceFirst(_svg, '.png');

  String? get small => SimklTmdbImages.url(_drawable, 'w342');
  String? get large => SimklTmdbImages.url(_drawable, 'w780');
  String? get original => SimklTmdbImages.original(_drawable);

  static List<SimklTmdbImage> listFrom(Object? v) => [
        for (final m in _maps(v))
          if (_text(m['file_path']) case final p?)
            SimklTmdbImage(p, language: _text(m['iso_639_1']), width: _int(m['width']), height: _int(m['height'])),
      ];
}

/// A video of `videos.results` (YouTube or Vimeo).
@immutable
class SimklTmdbVideo {
  final String key;
  final String site;
  final String name;
  final String type;
  final bool official;
  final String? language;
  final DateTime? publishedAt;

  const SimklTmdbVideo({
    required this.key,
    required this.site,
    required this.name,
    required this.type,
    this.official = false,
    this.language,
    this.publishedAt,
  });

  bool get isYouTube => site.toLowerCase() == 'youtube';

  String get url => isYouTube ? 'https://www.youtube.com/watch?v=$key' : 'https://vimeo.com/$key';

  String? get thumbnail => isYouTube ? 'https://img.youtube.com/vi/$key/hqdefault.jpg' : null;

  static SimklTmdbVideo? fromJson(Map<Object?, Object?> m) {
    final key = _text(m['key']);
    final site = _text(m['site']);
    if (key == null || site == null) return null;
    if (!const {'youtube', 'vimeo'}.contains(site.toLowerCase())) return null;
    return SimklTmdbVideo(
      key: key,
      site: site,
      name: _text(m['name']) ?? '',
      type: _text(m['type']) ?? '',
      official: m['official'] == true,
      language: _text(m['iso_639_1']),
      publishedAt: _date(m['published_at']),
    );
  }
}

/// A company (`production_companies`) or a network (`networks`).
@immutable
class SimklTmdbCompany {
  final int id;
  final String name;
  final String? logoPath;
  final String? country;

  const SimklTmdbCompany(this.id, this.name, {this.logoPath, this.country});

  String? get logoUrl => SimklTmdbImages.url(logoPath, 'w185');

  static List<SimklTmdbCompany> listFrom(Object? v) => [
        for (final m in _maps(v))
          if ((_int(m['id']), _text(m['name'])) case (final id?, final name?))
            SimklTmdbCompany(id, name, logoPath: _text(m['logo_path']), country: _text(m['origin_country'])),
      ];
}

/// One streaming service of `watch_providers` (JustWatch data).
@immutable
class SimklTmdbProvider {
  final int id;
  final String name;
  final String? logoPath;
  final int priority;

  const SimklTmdbProvider(this.id, this.name, {this.logoPath, this.priority = 999});

  String? get logoUrl => SimklTmdbImages.url(logoPath, 'w92');

  static List<SimklTmdbProvider> listFrom(Object? v) {
    final out = [
      for (final m in _maps(v))
        if ((_int(m['provider_id']), _text(m['provider_name'])) case (final id?, final name?))
          SimklTmdbProvider(id, name, logoPath: _text(m['logo_path']), priority: _int(m['display_priority']) ?? 999),
    ]..sort((a, b) => a.priority.compareTo(b.priority));
    return out;
  }
}

/// Where a title can be watched in one country: stream, free, with ads, rent, buy, and the TMDB
/// page that lists the offers (`link`).
@immutable
class SimklTmdbWatchRegion {
  final String? link;
  final List<SimklTmdbProvider> stream;
  final List<SimklTmdbProvider> free;
  final List<SimklTmdbProvider> ads;
  final List<SimklTmdbProvider> rent;
  final List<SimklTmdbProvider> buy;

  const SimklTmdbWatchRegion({
    this.link,
    this.stream = const [],
    this.free = const [],
    this.ads = const [],
    this.rent = const [],
    this.buy = const [],
  });

  bool get isEmpty => stream.isEmpty && free.isEmpty && ads.isEmpty && rent.isEmpty && buy.isEmpty;

  static SimklTmdbWatchRegion fromJson(Object? v) {
    final m = _map(v);
    return SimklTmdbWatchRegion(
      link: _text(m['link']),
      stream: SimklTmdbProvider.listFrom(m['flatrate']),
      free: SimklTmdbProvider.listFrom(m['free']),
      ads: SimklTmdbProvider.listFrom(m['ads']),
      rent: SimklTmdbProvider.listFrom(m['rent']),
      buy: SimklTmdbProvider.listFrom(m['buy']),
    );
  }
}

/// A release of a movie in one country (`release_dates`), or the age rating of a show there
/// (`content_ratings`, no date).
@immutable
class SimklTmdbRelease {
  final String country;
  final String? certification;
  final DateTime? date;

  /// TMDB's release type: 1 premiere, 2 limited, 3 theatrical, 4 digital, 5 physical, 6 TV.
  final int? type;
  final String? note;

  const SimklTmdbRelease(this.country, {this.certification, this.date, this.type, this.note});
}

/// A title of the recommendations, the similar titles or a collection.
@immutable
class SimklTmdbTitleRef {
  final int id;
  final bool isTv;
  final String title;
  final String? posterPath;
  final DateTime? date;
  final double? voteAverage;
  final int voteCount;

  const SimklTmdbTitleRef({
    required this.id,
    required this.isTv,
    required this.title,
    this.posterPath,
    this.date,
    this.voteAverage,
    this.voteCount = 0,
  });

  int? get year => date?.year;
  String? get posterUrl => SimklTmdbImages.url(posterPath, 'w342');

  static SimklTmdbTitleRef? fromJson(Map<Object?, Object?> m, {required bool defaultTv}) {
    final id = _int(m['id']);
    final type = _text(m['media_type']);
    final tv = type == null ? defaultTv : type == 'tv';
    final title = _text(m['title']) ?? _text(m['name']) ?? _text(m['original_title']) ?? _text(m['original_name']);
    if (id == null || title == null) return null;
    return SimklTmdbTitleRef(
      id: id,
      isTv: tv,
      title: title,
      posterPath: _text(m['poster_path']),
      date: _date(m['release_date']) ?? _date(m['first_air_date']),
      voteAverage: _double(m['vote_average']),
      voteCount: _int(m['vote_count']) ?? 0,
    );
  }

  static List<SimklTmdbTitleRef> listFrom(Iterable<Map<Object?, Object?>> list, {required bool defaultTv}) => [
        for (final m in list)
          if (fromJson(m, defaultTv: defaultTv) case final r?) r,
      ];
}

/// The collection a movie belongs to, with its movies by release date.
@immutable
class SimklTmdbCollection {
  final int id;
  final String name;
  final String? overview;
  final String? posterPath;
  final String? backdropPath;
  final List<SimklTmdbTitleRef> parts;

  const SimklTmdbCollection({
    required this.id,
    required this.name,
    this.overview,
    this.posterPath,
    this.backdropPath,
    this.parts = const [],
  });

  static SimklTmdbCollection? fromJson(Object? v) {
    final m = _map(v);
    final id = _int(m['id']);
    final name = _text(m['name']);
    if (id == null || name == null) return null;
    final parts = SimklTmdbTitleRef.listFrom(_maps(m['parts']), defaultTv: false)
      ..sort((a, b) {
        final da = a.date, db = b.date;
        if (da == null && db == null) return 0;
        if (da == null) return 1; // unreleased at the end
        if (db == null) return -1;
        return da.compareTo(db);
      });
    return SimklTmdbCollection(
      id: id,
      name: name,
      overview: _text(m['overview']),
      posterPath: _text(m['poster_path']),
      backdropPath: _text(m['backdrop_path']),
      parts: parts,
    );
  }
}

/// A user review of `reviews.results`.
@immutable
class SimklTmdbReview {
  final String id;
  final String author;
  final String? avatarPath;
  final double? rating;
  final String content;
  final DateTime? createdAt;
  final String? url;

  const SimklTmdbReview({
    required this.id,
    required this.author,
    required this.content,
    this.avatarPath,
    this.rating,
    this.createdAt,
    this.url,
  });

  /// TMDB writes Gravatar avatars as `/https://...`; others are TMDB paths.
  String? get avatarUrl {
    final p = avatarPath;
    if (p == null) return null;
    if (p.startsWith('/http')) return p.substring(1);
    return SimklTmdbImages.url(p, 'w45');
  }

  static SimklTmdbReview? fromJson(Map<Object?, Object?> m) {
    final content = _text(m['content']);
    final details = _map(m['author_details']);
    final author = _text(m['author']) ?? _text(details['username']) ?? _text(details['name']);
    if (content == null || author == null) return null;
    return SimklTmdbReview(
      id: _text(m['id']) ?? '$author:${content.hashCode}',
      author: author,
      content: content,
      avatarPath: _text(details['avatar_path']),
      rating: _double(details['rating']),
      createdAt: _date(m['created_at']),
      url: _text(m['url']),
    );
  }
}

/// A TMDB user list containing the title (`lists.results`).
@immutable
class SimklTmdbList {
  final int id;
  final String name;
  final String? description;
  final int itemCount;
  final int favoriteCount;
  final String? posterPath;
  final String? backdropPath;

  const SimklTmdbList({
    required this.id,
    required this.name,
    this.description,
    this.itemCount = 0,
    this.favoriteCount = 0,
    this.posterPath,
    this.backdropPath,
  });

  String get pageUrl => 'https://www.themoviedb.org/list/$id';
  String? get pictureUrl => SimklTmdbImages.url(backdropPath ?? posterPath, 'w300');

  static SimklTmdbList? fromJson(Map<Object?, Object?> m) {
    final id = _int(m['id']);
    final name = _text(m['name']);
    if (id == null || name == null) return null;
    return SimklTmdbList(
      id: id,
      name: name,
      description: _text(m['description']),
      itemCount: _int(m['item_count']) ?? 0,
      favoriteCount: _int(m['favorite_count']) ?? 0,
      posterPath: _text(m['poster_path']),
      backdropPath: _text(m['backdrop_path']),
    );
  }
}

/// A translation of the title (`translations.translations[]`).
@immutable
class SimklTmdbTranslation {
  final String language;
  final String? country;
  final String? title;
  final String? overview;
  final String? tagline;

  const SimklTmdbTranslation(this.language, {this.country, this.title, this.overview, this.tagline});

  /// `fr`, `pt-BR`.
  String get tag => country == null ? language : '$language-$country';
}

/// An alternative title in one country (`alternative_titles`).
@immutable
class SimklTmdbAltTitle {
  final String title;
  final String? country;
  final String? type;

  const SimklTmdbAltTitle(this.title, {this.country, this.type});
}

/// A season of a show (`seasons[]`); season 0 holds the specials.
@immutable
class SimklTmdbSeasonSummary {
  final int number;
  final String name;
  final int episodeCount;
  final DateTime? airDate;
  final String? posterPath;
  final String? overview;
  final double? voteAverage;

  const SimklTmdbSeasonSummary({
    required this.number,
    required this.name,
    this.episodeCount = 0,
    this.airDate,
    this.posterPath,
    this.overview,
    this.voteAverage,
  });

  bool get isSpecials => number == 0;
  String? get posterUrl => SimklTmdbImages.url(posterPath, 'w342');
}

/// The next or the last episode of a show (`next_episode_to_air`, `last_episode_to_air`).
@immutable
class SimklTmdbEpisodeRef {
  final int season;
  final int number;
  final String? name;
  final DateTime? airDate;
  final String? stillPath;
  final int? runtime;

  const SimklTmdbEpisodeRef({
    required this.season,
    required this.number,
    this.name,
    this.airDate,
    this.stillPath,
    this.runtime,
  });

  static SimklTmdbEpisodeRef? fromJson(Object? v) {
    final m = _map(v);
    final season = _int(m['season_number']);
    final number = _int(m['episode_number']);
    if (season == null || number == null) return null;
    return SimklTmdbEpisodeRef(
      season: season,
      number: number,
      name: _text(m['name']),
      airDate: _date(m['air_date']),
      stillPath: _text(m['still_path']),
      runtime: _int(m['runtime']),
    );
  }
}

/// The TMDB movie or show of a Simkl title page: every block of the metadata API's bundle the
/// page shows. Absent blocks are empty lists, never errors.
@immutable
class SimklTmdbTitle {
  final int id;
  final bool isTv;
  final String title;
  final String? originalTitle;
  final String? originalLanguage;
  final String? tagline;
  final String? overview;
  final String? status;
  final String? homepage;

  /// Movie: `release_date`; show: `first_air_date`.
  final DateTime? releaseDate;
  final DateTime? lastAirDate;

  /// Movie runtime, or a show's usual episode length, in minutes.
  final int? runtime;
  final int? budget;
  final int? revenue;
  final double? voteAverage;
  final int voteCount;
  final String? posterPath;
  final String? backdropPath;
  final List<String> genres;
  final List<String> keywords;
  final List<String> spokenLanguages;
  final List<String> productionCountries;
  final List<String> originCountries;
  final List<SimklTmdbCompany> companies;
  final List<SimklTmdbCompany> networks;

  /// A show's creators (`created_by`), as crew of the "Creator" department.
  final List<SimklTmdbCrewMember> creators;
  final SimklTmdbCredits credits;
  final List<SimklTmdbImage> posters;
  final List<SimklTmdbImage> backdrops;
  final List<SimklTmdbImage> logos;
  final List<SimklTmdbVideo> videos;

  /// Movies: every release by country; shows: the age rating by country.
  final List<SimklTmdbRelease> releases;
  final Map<String, SimklTmdbWatchRegion> watchProviders;

  /// `imdb_id`, `tvdb_id`, `wikidata_id`, `facebook_id`, `instagram_id`, `twitter_id`... as text.
  final Map<String, String> externalIds;
  final List<SimklTmdbTitleRef> recommendations;
  final List<SimklTmdbTitleRef> similar;
  final List<SimklTmdbReview> reviews;
  final List<SimklTmdbList> lists;
  final List<SimklTmdbTranslation> translations;
  final List<SimklTmdbAltTitle> alternativeTitles;
  final SimklTmdbCollection? collection;
  final List<SimklTmdbSeasonSummary> seasons;
  final int? numberOfSeasons;
  final int? numberOfEpisodes;

  /// TMDB's show type (`Scripted`, `Miniseries`, `Documentary`...).
  final String? showType;
  final SimklTmdbEpisodeRef? nextEpisode;
  final SimklTmdbEpisodeRef? lastEpisode;

  const SimklTmdbTitle({
    required this.id,
    required this.isTv,
    required this.title,
    this.originalTitle,
    this.originalLanguage,
    this.tagline,
    this.overview,
    this.status,
    this.homepage,
    this.releaseDate,
    this.lastAirDate,
    this.runtime,
    this.budget,
    this.revenue,
    this.voteAverage,
    this.voteCount = 0,
    this.posterPath,
    this.backdropPath,
    this.genres = const [],
    this.keywords = const [],
    this.spokenLanguages = const [],
    this.productionCountries = const [],
    this.originCountries = const [],
    this.companies = const [],
    this.networks = const [],
    this.creators = const [],
    this.credits = const SimklTmdbCredits(),
    this.posters = const [],
    this.backdrops = const [],
    this.logos = const [],
    this.videos = const [],
    this.releases = const [],
    this.watchProviders = const {},
    this.externalIds = const {},
    this.recommendations = const [],
    this.similar = const [],
    this.reviews = const [],
    this.lists = const [],
    this.translations = const [],
    this.alternativeTitles = const [],
    this.collection,
    this.seasons = const [],
    this.numberOfSeasons,
    this.numberOfEpisodes,
    this.showType,
    this.nextEpisode,
    this.lastEpisode,
  });

  SimklTmdbTarget get target => SimklTmdbTarget(id, isTv: isTv);
  String get pageUrl => target.pageUrl;
  String? get backdropUrl => SimklTmdbImages.url(backdropPath, 'w1280');
  String? get posterUrl => SimklTmdbImages.url(posterPath, 'w500');

  /// The IMDb id (`tt0133093`), from the external ids.
  String? get imdbId => externalIds['imdb_id'];

  /// The logo in [language] (`en`, `ja`), else English, else one without a language; TMDB
  /// lists them best first.
  String? logoFor(String language) {
    for (final lang in <String?>{language, 'en', null}) {
      for (final l in logos) {
        if (l.language == lang) return l.large;
      }
    }
    return null;
  }

  /// Seasons to list: the regular ones by number, the specials last (computed once).
  List<SimklTmdbSeasonSummary> get orderedSeasons => _orderedSeasons[this] ??= [
        ...seasons.where((s) => !s.isSpecials),
        ...seasons.where((s) => s.isSpecials),
      ];

  /// The `w780` URL of every poster (computed once).
  List<String> get posterUrls => _posterUrls[this] ??= [
        for (final p in posters)
          if (p.large case final u?) u,
      ];

  /// Every poster, backdrop and logo: its `w780` URL and its original one (computed once).
  ({List<String> thumbs, List<String> originals}) get pictures => _pictures[this] ??= () {
        final thumbs = <String>[];
        final originals = <String>[];
        for (final p in [...posters, ...backdrops, ...logos]) {
          final small = p.large, big = p.original;
          if (small == null || big == null) continue;
          thumbs.add(small);
          originals.add(big);
        }
        return (thumbs: thumbs, originals: originals);
      }();

  /// Offers in [country] (ISO 3166-1, `FR`), null when TMDB lists none there.
  SimklTmdbWatchRegion? providersIn(String country) {
    final region = watchProviders[country.toUpperCase()];
    return region == null || region.isEmpty ? null : region;
  }

  /// The age rating in [country], else in the US; a movie's theatrical one first.
  String? certificationIn(String country) {
    for (final c in <String>{country.toUpperCase(), 'US'}) {
      final inCountry = releases.where((r) => r.country == c && r.certification != null).toList()
        ..sort((a, b) => (a.type == 3 ? 0 : 1).compareTo(b.type == 3 ? 0 : 1));
      if (inCountry.isNotEmpty) return inCountry.first.certification;
    }
    return null;
  }

  /// One line per country: the first release (and its age rating), by date.
  List<SimklTmdbRelease> get releasesByCountry {
    final first = <String, SimklTmdbRelease>{};
    for (final r in releases) {
      final kept = first[r.country];
      if (kept == null) {
        first[r.country] = r;
        continue;
      }
      final earlier = r.date != null && (kept.date == null || r.date!.isBefore(kept.date!));
      if (earlier) {
        first[r.country] = SimklTmdbRelease(r.country,
            certification: r.certification ?? kept.certification, date: r.date, type: r.type, note: r.note);
      } else if (kept.certification == null && r.certification != null) {
        first[r.country] = SimklTmdbRelease(kept.country,
            certification: r.certification, date: kept.date, type: kept.type, note: kept.note);
      }
    }
    final out = first.values.toList()
      ..sort((a, b) {
        final da = a.date, db = b.date;
        if (da == null && db == null) return a.country.compareTo(b.country);
        if (da == null) return 1;
        if (db == null) return -1;
        final byDate = da.compareTo(db);
        return byDate != 0 ? byDate : a.country.compareTo(b.country);
      });
    return out;
  }

  /// The translation for [tag] (`fr`, `pt-BR`; a translation of the same language otherwise).
  SimklTmdbTranslation? translationFor(String tag) {
    final parts = tag.split(_tagSeparator);
    final lang = parts.first.toLowerCase();
    final country = parts.length > 1 ? parts[1].toUpperCase() : null;
    SimklTmdbTranslation? sameLanguage;
    for (final t in translations) {
      if (t.language != lang) continue;
      if (country == null || t.country == country) return t;
      sameLanguage ??= t;
    }
    return sameLanguage;
  }

  /// Parses the bundle; null when [json] is not a TMDB movie or show.
  static SimklTmdbTitle? fromJson(Object? json, {required bool isTv}) {
    if (json is! Map) return null;
    final id = _int(json['id']);
    final title = _text(isTv ? json['name'] : json['title']) ?? _text(json['title']) ?? _text(json['name']);
    if (id == null || title == null) return null;
    final images = _map(json['images']);
    final keywords = _map(json['keywords']);
    final runTimes = json['episode_run_time'];

    final releases = <SimklTmdbRelease>[
      for (final c in _results(json['release_dates']))
        if (_text(c['iso_3166_1']) case final country?)
          for (final r in _maps(c['release_dates']))
            SimklTmdbRelease(
              country,
              certification: _text(r['certification']),
              date: _date(r['release_date']),
              type: _int(r['type']),
              note: _text(r['note']),
            ),
      for (final c in _results(json['content_ratings']))
        if ((_text(c['iso_3166_1']), _text(c['rating'])) case (final country?, final rating?))
          SimklTmdbRelease(country, certification: rating),
    ];

    final providers = <String, SimklTmdbWatchRegion>{};
    _map(_map(json['watch_providers'])['results']).forEach((k, v) {
      if (k is String && k.length == 2) providers[k.toUpperCase()] = SimklTmdbWatchRegion.fromJson(v);
    });

    final ext = <String, String>{};
    _map(json['external_ids']).forEach((k, v) {
      final value = v is num ? '$v' : _text(v);
      if (k is String && value != null && value.isNotEmpty) ext[k] = value;
    });
    if (_text(json['imdb_id']) case final imdb? when !ext.containsKey('imdb_id')) ext['imdb_id'] = imdb;

    final translations = <SimklTmdbTranslation>[
      for (final t in _maps(_map(json['translations'])['translations']))
        if (_text(t['iso_639_1']) case final lang?)
          SimklTmdbTranslation(
            lang,
            country: _text(t['iso_3166_1']),
            title: _text(_map(t['data'])['title']) ?? _text(_map(t['data'])['name']),
            overview: _text(_map(t['data'])['overview']),
            tagline: _text(_map(t['data'])['tagline']),
          ),
    ];

    final alt = _map(json['alternative_titles']);
    final altTitles = <SimklTmdbAltTitle>[
      for (final a in [..._maps(alt['titles']), ..._maps(alt['results'])])
        if (_text(a['title']) case final t?) SimklTmdbAltTitle(t, country: _text(a['iso_3166_1']), type: _text(a['type'])),
    ];

    return SimklTmdbTitle(
      id: id,
      isTv: isTv,
      title: title,
      originalTitle: _text(json['original_title']) ?? _text(json['original_name']),
      originalLanguage: _text(json['original_language']),
      tagline: _text(json['tagline']),
      overview: _text(json['overview']),
      status: _text(json['status']),
      homepage: _text(json['homepage']),
      releaseDate: _date(json['release_date']) ?? _date(json['first_air_date']),
      lastAirDate: _date(json['last_air_date']),
      runtime: _int(json['runtime']) ?? (runTimes is List && runTimes.isNotEmpty ? _int(runTimes.first) : null),
      budget: _int(json['budget']),
      revenue: _int(json['revenue']),
      voteAverage: _double(json['vote_average']),
      voteCount: _int(json['vote_count']) ?? 0,
      posterPath: _text(json['poster_path']),
      backdropPath: _text(json['backdrop_path']),
      genres: _names(json['genres']),
      keywords: _names(keywords['keywords'] ?? keywords['results']),
      spokenLanguages: _names(json['spoken_languages'], 'english_name'),
      productionCountries: _names(json['production_countries']),
      originCountries: [
        if (json['origin_country'] is List)
          for (final c in json['origin_country'] as List)
            if (_text(c) case final code?) code,
      ],
      companies: SimklTmdbCompany.listFrom(json['production_companies']),
      networks: SimklTmdbCompany.listFrom(json['networks']),
      creators: [
        for (final m in _maps(json['created_by']))
          if ((_int(m['id']), _text(m['name'])) case (final pid?, final name?))
            SimklTmdbCrewMember(
              id: pid,
              name: name,
              department: 'Creator',
              jobs: const ['Creator'],
              profilePath: _text(m['profile_path']),
            ),
      ],
      credits: SimklTmdbCredits.fromJson(json),
      posters: SimklTmdbImage.listFrom(images['posters']),
      backdrops: SimklTmdbImage.listFrom(images['backdrops']),
      logos: SimklTmdbImage.listFrom(images['logos']),
      videos: [
        for (final v in _results(json['videos']))
          if (SimklTmdbVideo.fromJson(v) case final video?) video,
      ],
      releases: releases,
      watchProviders: providers,
      externalIds: ext,
      recommendations: SimklTmdbTitleRef.listFrom(_results(json['recommendations']), defaultTv: isTv),
      similar: SimklTmdbTitleRef.listFrom(_results(json['similar']), defaultTv: isTv),
      reviews: [
        for (final r in _results(json['reviews']))
          if (SimklTmdbReview.fromJson(r) case final review?) review,
      ],
      lists: [
        for (final l in _results(json['lists']))
          if (SimklTmdbList.fromJson(l) case final list?) list,
      ],
      translations: translations,
      alternativeTitles: altTitles,
      collection: isTv ? null : SimklTmdbCollection.fromJson(json['collection']),
      seasons: [
        for (final s in _maps(json['seasons']))
          if (_int(s['season_number']) case final n?)
            SimklTmdbSeasonSummary(
              number: n,
              name: _text(s['name']) ?? '', // the card names it in the app's language
              episodeCount: _int(s['episode_count']) ?? 0,
              airDate: _date(s['air_date']),
              posterPath: _text(s['poster_path']),
              overview: _text(s['overview']),
              voteAverage: _double(s['vote_average']),
            ),
      ],
      numberOfSeasons: _int(json['number_of_seasons']),
      numberOfEpisodes: _int(json['number_of_episodes']),
      showType: isTv ? _text(json['type']) : null,
      nextEpisode: SimklTmdbEpisodeRef.fromJson(json['next_episode_to_air']),
      lastEpisode: SimklTmdbEpisodeRef.fromJson(json['last_episode_to_air']),
    );
  }
}
