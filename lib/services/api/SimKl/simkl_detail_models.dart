import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart' show SimklImages;
import 'package:mywatchlist/services/api/SimKl/simkl_title_language.dart';

// Plain immutable data: everything here crosses isolates (parsed by `Isolate.run`).

int? _int(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v.trim()) : null);
double? _double(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v.trim()) : null);
String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
List<Object?> _list(Object? v) => v is List ? v : const [];
Map<String, Object?> _map(Object? v) => v is Map ? v.cast<String, Object?>() : const {};

/// Text of an overview that may carry HTML line breaks (`<br>`, shows and movies).
String? _plain(Object? v) {
  final t = _text(v);
  if (t == null) return null;
  final out = t
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
  return out.isEmpty ? null : out;
}

/// `"24%"` → 24.
double? parsePercent(Object? v) {
  if (v is num) return v.toDouble();
  final s = _text(v);
  if (s == null) return null;
  return double.tryParse(s.replaceAll('%', '').replaceAll(',', '.').trim());
}

/// Picture URLs of Simkl's paths (`"10/108215c95bbe0c40c"`); full URLs are kept.
abstract final class SimklMediaImages {
  /// Background picture (`fanart`), `_mobile` size.
  static String? fanart(Object? path) => _build('fanart', path, 'mobile');

  /// Episode still (`img` of `/anime/episodes`), `_w` size.
  static String? episode(Object? path) => _build('episodes', path, 'w');

  static String? poster(Object? path) => SimklImages.poster(path);

  static String? _build(String folder, Object? path, String size) {
    final p = _text(path);
    if (p == null) return null;
    if (p.startsWith('http')) return p;
    return 'https://simkl.in/$folder/${p}_$size.jpg';
  }
}

/// One rating source of a title (`ratings.simkl`, `ratings.mal`, `ratings.imdb`).
@immutable
class SimklRating {
  final double rating;
  final int? votes;

  const SimklRating(this.rating, this.votes);

  static SimklRating? fromJson(Object? raw) {
    final m = _map(raw);
    final r = _double(m['rating']);
    if (r == null || r <= 0) return null;
    return SimklRating(r, _int(m['votes']));
  }
}

/// Day, time and zone a title airs at (`airs`).
@immutable
class SimklAirs {
  final String? day;
  final String? time;
  final String? timezone;

  const SimklAirs({this.day, this.time, this.timezone});

  bool get isEmpty => day == null && time == null;

  static SimklAirs? fromJson(Object? raw) {
    final m = _map(raw);
    final a = SimklAirs(day: _text(m['day']), time: _text(m['time']), timezone: _text(m['timezone']));
    return a.isEmpty ? null : a;
  }
}

/// A YouTube trailer.
@immutable
class SimklTrailer {
  final String youtubeId;
  final String? name;

  const SimklTrailer(this.youtubeId, this.name);

  String get thumbnail => 'https://img.youtube.com/vi/$youtubeId/hqdefault.jpg';
  String get url => 'https://www.youtube.com/watch?v=$youtubeId';
}

/// Another title linked from the record: a relation, a users' recommendation or a similar title.
@immutable
class SimklLinkedTitle {
  final int simklId;
  final String? slug;
  final int? malId;
  final String title;
  final String? enTitle;
  final int? year;
  final String? posterUrl;
  final String? animeType;

  /// The catalogue of the title (`type` of the item); null when the item does not say (then it
  /// is in the catalogue of the page that lists it).
  final SimklKind? kind;

  /// Relations only: `sequel`, `prequel`, `side_story`, `summary`…
  final String? relationType;

  /// Relations only: false when Simkl lists the title as a relation of a relation (`is_direct`
  /// false: its [relationType] is how it relates to the franchise, not to this record).
  final bool isDirect;

  /// Recommendations only: share of the users who recommended it (`users_percent`) and how many.
  final double? usersPercent;
  final int? usersCount;

  const SimklLinkedTitle({
    required this.simklId,
    required this.title,
    this.slug,
    this.malId,
    this.enTitle,
    this.year,
    this.posterUrl,
    this.animeType,
    this.kind,
    this.relationType,
    this.isDirect = true,
    this.usersPercent,
    this.usersCount,
  });

  static SimklLinkedTitle? fromJson(Object? raw) {
    final m = _map(raw);
    final ids = _map(m['ids']);
    final id = _int(ids['simkl']) ?? _int(ids['simkl_id']);
    final title = _text(m['title']);
    if (id == null || title == null) return null;
    return SimklLinkedTitle(
      simklId: id,
      slug: _text(ids['slug']),
      malId: _int(ids['mal']),
      title: title,
      enTitle: _text(m['en_title']),
      year: _int(m['year']),
      posterUrl: SimklMediaImages.poster(m['poster']),
      animeType: _text(m['anime_type']),
      kind: SimklKind.ofType(m['type'] ?? m['endpoint_type']),
      relationType: _text(m['relation_type']),
      isDirect: m['is_direct'] != false,
      usersPercent: parsePercent(m['users_percent']),
      usersCount: _int(m['users_count']),
    );
  }

  static List<SimklLinkedTitle> listFrom(Object? raw) =>
      _list(raw).map(SimklLinkedTitle.fromJson).whereType<SimklLinkedTitle>().toList();
}

/// One title of a Simkl franchise (`franchises[].top_items[]` of a record).
@immutable
class SimklFranchiseItem {
  final int simklId;
  final SimklKind kind;
  final String title;
  final String? slug;
  final int? year;

  /// `release_date` (`2008-07-16`).
  final String? releaseDate;
  final String? posterUrl;

  /// TMDB id of the title (`ids.tmdb`), to match a TMDB collection part.
  final int? tmdbId;

  const SimklFranchiseItem({
    required this.simklId,
    required this.kind,
    required this.title,
    this.slug,
    this.year,
    this.releaseDate,
    this.posterUrl,
    this.tmdbId,
  });

  static SimklFranchiseItem? fromJson(Object? raw) {
    final m = _map(raw);
    final ids = _map(m['ids']);
    final id = _int(ids['simkl']) ?? _int(ids['simkl_id']);
    final title = _text(m['title']);
    final kind = SimklKind.ofType(m['type']);
    if (id == null || title == null || kind == null) return null;
    return SimklFranchiseItem(
      simklId: id,
      kind: kind,
      title: title,
      slug: _text(ids['slug']),
      year: _int(m['year']),
      releaseDate: _text(m['release_date']),
      posterUrl: SimklMediaImages.poster(m['poster']),
      tmdbId: _int(ids['tmdb']),
    );
  }
}

/// A franchise Simkl groups the record in (`franchises[]`): its name, how many titles it has
/// and the first of them (`top_items`, at most five).
@immutable
class SimklFranchise {
  final int id;
  final String name;

  /// Titles of the franchise on Simkl (`counts.items`); more than [items] when Simkl cut the list.
  final int count;
  final List<SimklFranchiseItem> items;

  const SimklFranchise({required this.id, required this.name, required this.count, this.items = const []});

  /// Every title of the franchise is in [items].
  bool get complete => count <= items.length;

  static SimklFranchise? fromJson(Object? raw) {
    final m = _map(raw);
    final id = _int(m['id']);
    final name = _text(m['name']);
    if (id == null || name == null) return null;
    final items = _list(m['top_items']).map(SimklFranchiseItem.fromJson).whereType<SimklFranchiseItem>().toList();
    return SimklFranchise(id: id, name: name, count: _int(_map(m['counts'])['items']) ?? items.length, items: items);
  }

  static List<SimklFranchise> listFrom(Object? raw) =>
      _list(raw).map(SimklFranchise.fromJson).whereType<SimklFranchise>().toList();
}

/// The full record of `GET /{tv|anime|movies}/{id}` (Simkl API, Cloudflare-cached, not counted).
@immutable
class SimklTitle {
  final SimklKind kind;
  final int simklId;
  final String? slug;
  final int? malId;
  final String title;

  /// Simkl's own `title` before the profile's title language was applied (null: [title]).
  final String? defaultTitle;
  final String? enTitle;
  final int? year;
  final String? animeType;
  final String? posterUrl;
  final String? fanartUrl;
  final int? rank;
  final double? dropRate;
  final int? runtime;
  final String? certification;
  final String? country;
  final String? originalLanguage;
  final String? overview;
  final List<String> genres;
  final String? network;
  final String? status;
  final String? firstAired;
  final String? lastAired;
  final SimklAirs? airs;
  final int? totalEpisodes;
  final String? seasonNameYear;
  final List<String> studios;
  final List<String> altTitles;

  /// Movies: release day (`released`), director, budget and box office in US dollars.
  final String? released;
  final String? director;
  final int? budget;
  final int? revenue;

  /// Shows: `2008 - 2013`.
  final String? yearStartEnd;

  /// Every external id the record carries (`anilist`, `kitsu`, `imdb`, `tmdb`, `tvdb`, `anidb`,
  /// `mal`...), by key, as text; Simkl's own ids (`simkl`, `simkl_id`, `slug`) are left out.
  final Map<String, String> externalIds;
  final String? titleRomaji;
  final SimklRating? simklRating;
  final SimklRating? malRating;
  final SimklRating? imdbRating;
  final List<SimklTrailer> trailers;
  final List<SimklLinkedTitle> relations;
  final List<SimklLinkedTitle> recommendations;
  final List<SimklLinkedTitle> similar;

  /// The franchises Simkl groups the title in (shows and movies).
  final List<SimklFranchise> franchises;

  const SimklTitle({
    this.kind = SimklKind.anime,
    required this.simklId,
    required this.title,
    this.defaultTitle,
    this.slug,
    this.malId,
    this.enTitle,
    this.year,
    this.animeType,
    this.posterUrl,
    this.fanartUrl,
    this.rank,
    this.dropRate,
    this.runtime,
    this.certification,
    this.country,
    this.originalLanguage,
    this.overview,
    this.genres = const [],
    this.network,
    this.status,
    this.firstAired,
    this.lastAired,
    this.airs,
    this.totalEpisodes,
    this.seasonNameYear,
    this.studios = const [],
    this.altTitles = const [],
    this.released,
    this.director,
    this.budget,
    this.revenue,
    this.yearStartEnd,
    this.externalIds = const {},
    this.titleRomaji,
    this.simklRating,
    this.malRating,
    this.imdbRating,
    this.trailers = const [],
    this.relations = const [],
    this.recommendations = const [],
    this.similar = const [],
    this.franchises = const [],
  });

  /// Null for Simkl's `[]` (unknown id) or a record without id and title.
  /// [kind] is the catalogue the record was asked from (the record's own `type` wins).
  static SimklTitle? fromJson(
    Object? raw, {
    int? fallbackId,
    SimklTitleLanguage? language,
    SimklKind kind = SimklKind.anime,
  }) {
    if (raw is! Map) return null;
    final m = raw.cast<String, Object?>();
    final ids = _map(m['ids']);
    final id = _int(ids['simkl']) ?? _int(ids['simkl_id']) ?? fallbackId;
    final title = _text(m['title']);
    if (id == null || title == null) return null;
    final ratings = _map(m['ratings']);
    final altNames = _list(m['alt_titles']).map((a) => a is Map ? _text(a['name']) : null).whereType<String>().toList();
    final romaji = _text(m['title_romaji']);
    return SimklTitle(
      kind: SimklKind.ofType(m['type']) ?? kind,
      simklId: id,
      slug: _text(ids['slug']),
      malId: _int(ids['mal']),
      title: SimklTitlePreference.pick(
        language ?? SimklTitlePreference.language,
        title,
        romaji: romaji,
        original: altNames.isEmpty ? null : altNames.first,
      ),
      defaultTitle: title,
      titleRomaji: romaji,
      externalIds: {
        for (final e in ids.entries)
          if (!const {'simkl', 'simkl_id', 'slug'}.contains(e.key))
            if (_text(e.value is num ? '${e.value}' : e.value) case final v?) e.key: v,
      },
      enTitle: _text(m['en_title']),
      year: _int(m['year']),
      animeType: _text(m['anime_type']),
      posterUrl: SimklMediaImages.poster(m['poster']),
      fanartUrl: SimklMediaImages.fanart(m['fanart']),
      rank: _int(m['rank']),
      dropRate: parsePercent(m['droprate'] ?? m['drop_rate']),
      runtime: _int(m['runtime']),
      certification: _text(m['certification']),
      country: _text(m['country']),
      originalLanguage: _text(m['original_language']),
      overview: _plain(m['overview']),
      genres: _list(m['genres']).map(_text).whereType<String>().toList(),
      network: _text(m['network']),
      status: _text(m['status']),
      firstAired: _text(m['first_aired']),
      lastAired: _text(m['last_aired']),
      airs: SimklAirs.fromJson(m['airs']),
      totalEpisodes: _int(m['total_episodes']),
      seasonNameYear: _text(m['season_name_year']),
      studios: _list(m['studios']).map((s) => s is Map ? _text(s['name']) : _text(s)).whereType<String>().toList(),
      altTitles: altNames,
      released: _text(m['released']),
      director: _text(m['director']),
      budget: _int(m['budget']),
      revenue: _int(m['revenue']),
      yearStartEnd: _text(m['year_start_end']),
      simklRating: SimklRating.fromJson(ratings['simkl']),
      malRating: SimklRating.fromJson(ratings['mal']),
      imdbRating: SimklRating.fromJson(ratings['imdb']),
      trailers: [
        for (final t in _list(m['trailers']))
          if (t is Map && _text(t['youtube']) != null) SimklTrailer(_text(t['youtube'])!, _text(t['name'])),
      ],
      relations: SimklLinkedTitle.listFrom(m['relations']),
      recommendations: SimklLinkedTitle.listFrom(m['users_recommendations']),
      similar: SimklLinkedTitle.listFrom(m['similar']),
      franchises: SimklFranchise.listFrom(m['franchises']),
    );
  }

  /// The public page of the title on simkl.com.
  String get pageUrl => kind.pageUrl(simklId, slug);
}

/// One row of `GET /anime/episodes/{id}`.
@immutable
class SimklEpisode {
  final String title;

  /// Shows: the season (0 = specials); null for anime (one absolute numbering).
  final int? season;
  final int? number;
  final bool isSpecial;
  final bool aired;
  final String? description;
  final String? imageUrl;
  final DateTime? date;
  final int? runtime;

  const SimklEpisode({
    required this.title,
    this.season,
    this.number,
    this.isSpecial = false,
    this.aired = true,
    this.description,
    this.imageUrl,
    this.date,
    this.runtime,
  });

  static SimklEpisode? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = raw.cast<String, Object?>();
    final number = _int(m['episode']);
    final title = _text(m['title']);
    if (title == null && number == null) return null;
    final season = _int(m['season']);
    return SimklEpisode(
      title: title ?? '',
      season: season,
      number: number,
      isSpecial: m['type'] == 'special' || season == 0,
      aired: m['aired'] != false,
      description: _text(m['description']),
      imageUrl: SimklMediaImages.episode(m['img']),
      date: DateTime.tryParse(_text(m['date']) ?? ''),
      runtime: _int(m['runtime']),
    );
  }

  /// `S2E5` for a show's episode, `5` otherwise.
  String get code => season != null && season! > 0 && number != null ? 'S${season}E$number' : '${number ?? ''}';

  static List<SimklEpisode> listFrom(Object? raw) => _list(raw).map(SimklEpisode.fromJson).whereType<SimklEpisode>().toList();
}

// ---------------------------------------------------------------------------------------------
// Scraped from simkl.com (title page and its reviews / comments / memos sub-pages).
// A null section means its selector did not match: the page hides that section.

/// Watcher statuses of the distribution block.
enum SimklWatcherStatus { watching, planToWatch, completed, onHold, dropped }

/// One bar of the watcher distribution.
@immutable
class SimklWatcherBucket {
  final SimklWatcherStatus status;
  final int users;
  final double? percent;

  const SimklWatcherBucket(this.status, this.users, this.percent);
}

/// Watchers by status, with the total Simkl prints.
@immutable
class SimklWatchers {
  final List<SimklWatcherBucket> buckets;
  final int? total;

  const SimklWatchers(this.buckets, this.total);

  int get sum => buckets.fold(0, (a, b) => a + b.users);
}

/// Counters of the reactions tab bar (null = the tab was not on the page).
@immutable
class SimklCounters {
  final int? reactions;
  final int? reviews;
  final int? comments;
  final int? memos;

  const SimklCounters({this.reactions, this.reviews, this.comments, this.memos});

  bool get isEmpty => reactions == null && reviews == null && comments == null && memos == null;
}

enum SimklReviewTone { positive, neutral, negative }

/// "100% positive reviews, 6 positive, 0 neutral, 0 negative".
@immutable
class SimklReviewSummary {
  final double? positivePercent;
  final int positive;
  final int neutral;
  final int negative;

  const SimklReviewSummary({this.positivePercent, this.positive = 0, this.neutral = 0, this.negative = 0});

  int get total => positive + neutral + negative;
}

/// The sub-scores of a review (Story, Animation, Sound, Character, Enjoyment).
enum SimklReviewAspect { story, animation, sound, character, enjoyment }

@immutable
class SimklReview {
  final String author;
  final String? authorUrl;
  final String? avatarUrl;
  final String? date;
  final String? title;
  final String? url;
  final int? overall;
  final Map<SimklReviewAspect, int> scores;
  final SimklReviewTone? tone;

  /// The excerpt Simkl prints (paragraphs separated by blank lines, "read more" removed).
  final String text;
  final bool truncated;
  final int? helpful;
  final int? helpfulTotal;

  const SimklReview({
    required this.author,
    required this.text,
    this.authorUrl,
    this.avatarUrl,
    this.date,
    this.title,
    this.url,
    this.overall,
    this.scores = const {},
    this.tone,
    this.truncated = false,
    this.helpful,
    this.helpfulTotal,
  });
}

/// Reviews block: the summary (null when the page has no review yet) and the cards.
@immutable
class SimklReviews {
  final SimklReviewSummary? summary;
  final List<SimklReview> items;

  const SimklReviews(this.summary, this.items);
}

@immutable
class SimklComment {
  final String id;
  final String author;
  final String? authorUrl;
  final String? avatarUrl;
  final String text;

  /// Relative time Simkl prints ("2 years ago") and the exact one of its tooltip.
  final String? ago;
  final String? exactTime;
  final int likes;
  final bool spoiler;
  final bool vip;

  /// 0 for a top-level comment, 1+ for replies.
  final int depth;

  const SimklComment({
    required this.id,
    required this.author,
    required this.text,
    this.authorUrl,
    this.avatarUrl,
    this.ago,
    this.exactTime,
    this.likes = 0,
    this.spoiler = false,
    this.vip = false,
    this.depth = 0,
  });
}

@immutable
class SimklMemo {
  final String author;
  final String? authorUrl;
  final String text;
  final int likes;

  /// Rating bucket of its column ("memos with 6-10 stars ratings"): low and high bounds.
  final int? minStars;
  final int? maxStars;

  const SimklMemo({
    required this.author,
    required this.text,
    this.authorUrl,
    this.likes = 0,
    this.minStars,
    this.maxStars,
  });
}

/// An outside link of the About table (Crunchyroll, LiveChart, AniList…).
@immutable
class SimklLink {
  final String name;
  final String url;

  const SimklLink(this.name, this.url);
}

/// Everything read from the title page. Each field is null when its block was not found.
@immutable
class SimklTitlePage {
  final SimklWatchers? watchers;
  final SimklCounters? counters;
  final SimklReviews? reviews;
  final List<String>? tags;
  final List<SimklLink>? links;
  final List<String>? studios;
  final List<String>? producers;
  final List<String>? licensors;

  const SimklTitlePage({
    this.watchers,
    this.counters,
    this.reviews,
    this.tags,
    this.links,
    this.studios,
    this.producers,
    this.licensors,
  });

  static const empty = SimklTitlePage();
}

/// The pages of a title on other sites, from its external ids: AniList, Kitsu, MyAnimeList,
/// IMDb, TMDB, TVDB, AniDB, in that order; an id Simkl gives without a known page is left out.
List<({String name, String url})> simklExternalLinks(
  Map<String, String> ids, {
  String? animeType,
  SimklKind kind = SimklKind.anime,
}) {
  final movie = kind == SimklKind.movie || animeType?.toLowerCase() == 'movie';
  String? id(String key) => ids[key];
  return [
    if (id('anilist') case final v?) (name: 'AniList', url: 'https://anilist.co/anime/$v'),
    if (id('kitsu') case final v?) (name: 'Kitsu', url: 'https://kitsu.app/anime/$v'),
    if (id('mal') case final v?) (name: 'MyAnimeList', url: 'https://myanimelist.net/anime/$v'),
    if (id('imdb') case final v?) (name: 'IMDb', url: 'https://www.imdb.com/title/$v/'),
    if (id('tmdb') case final v?) (name: 'TMDB', url: 'https://www.themoviedb.org/${movie ? 'movie' : 'tv'}/$v'),
    if (id('tvdb') case final v?)
      (name: 'TVDB', url: movie ? 'https://thetvdb.com/?tab=movie&id=$v' : 'https://thetvdb.com/?tab=series&id=$v'),
    if (id('letterboxd') case final v?) (name: 'Letterboxd', url: 'https://letterboxd.com/film/$v/'),
    if (id('anidb') case final v?) (name: 'AniDB', url: 'https://anidb.net/anime/$v'),
  ];
}

/// One reaction of an episode page's "What do you think?" box: its name as Simkl prints it
/// (`Upvote`, `Funny`, `Love`, `Surprised`, `Angry`, `Sad`) and how many people picked it.
@immutable
class SimklReaction {
  final String name;
  final int count;

  const SimklReaction(this.name, this.count);

  /// Simkl's emoji for the reaction (`https://eu.simkl.in/emoji/upvote-512x512.png`).
  String get emojiUrl => 'https://eu.simkl.in/emoji/${name.toLowerCase()}-512x512.png';
}

/// What an episode page of simkl.com adds to the API's episode: its other titles (romaji,
/// native, alternative), the content rating, the network, the reactions. Also the title,
/// synopsis, picture, date and runtime the page shows, for an episode the API has no copy of.
/// Each field is null (or empty) when its block was not found.
@immutable
class SimklEpisodePage {
  final String? title;
  final List<String> otherTitles;
  final String? description;
  final String? imageUrl;
  final String? aired;
  final String? rating;
  final int? runtime;
  final String? network;
  final List<SimklReaction> reactions;

  /// "6 responses": the people who reacted.
  final int? responses;

  const SimklEpisodePage({
    this.title,
    this.otherTitles = const [],
    this.description,
    this.imageUrl,
    this.aired,
    this.rating,
    this.runtime,
    this.network,
    this.reactions = const [],
    this.responses,
  });

  int get reactionCount => reactions.fold(0, (sum, r) => sum + r.count);
}
