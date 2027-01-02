import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Anilist/anilist_disk_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_json.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_viewer.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_anilist_v2.dart';
import 'package:mywatchlist/widgets/user/sync/sync_entry.dart' show SyncDates;

List<Map<String, dynamic>> _maps(Object? v) => [
      if (v is List)
        for (final e in v)
          if (e is Map<String, dynamic>) e,
    ];
List<Map<String, dynamic>> _edges(Object? connection) => connection is Map ? _maps(connection['edges']) : const [];
List<Map<String, dynamic>> _nodes(Object? connection) => connection is Map ? _maps(connection['nodes']) : const [];
DateTime? _time(Object? v) =>
    v is num && v > 0 ? DateTime.fromMillisecondsSinceEpoch(v.toInt() * 1000, isUtc: true) : null;

/// A small title of AniList (relations, recommendations, the recommend picker).
@immutable
class AnilistTitleRef {
  final int id;

  /// `anime` or `manga`.
  final String category;
  final String title;
  final String? coverUrl;
  final String? format;
  final String? status;
  final int? year;

  /// 0-100 (`weightedScore`), null when unknown.
  final int? score;

  /// The signed-in user's list status (`CURRENT`…), null when not on the list.
  final String? listStatus;

  const AnilistTitleRef({
    required this.id,
    required this.category,
    required this.title,
    this.coverUrl,
    this.format,
    this.status,
    this.year,
    this.score,
    this.listStatus,
  });

  static const String fields = 'id type format status(version: 2) seasonYear '
      'title { userPreferred } coverImage { large } weightedScore mediaListEntry { status }';

  static AnilistTitleRef? fromJson(Object? json) {
    if (json is! Map || json['id'] is! num) return null;
    final title = json['title'];
    final cover = json['coverImage'];
    final entry = json['mediaListEntry'];
    final score = anilistInt(json['weightedScore']);
    return AnilistTitleRef(
      id: anilistInt(json['id']),
      category: json['type'] == 'MANGA' ? 'manga' : 'anime',
      title: title is Map ? anilistText(title['userPreferred']) ?? '' : '',
      coverUrl: cover is Map ? anilistText(cover['large']) : null,
      format: anilistText(json['format']),
      status: anilistText(json['status']),
      year: anilistIntOrNull(json['seasonYear']),
      score: score > 0 ? score : null,
      listStatus: entry is Map ? anilistText(entry['status']) : null,
    );
  }
}

/// A person of a title's characters or staff rows (character, voice actor, staff member).
@immutable
class AnilistMediaPerson {
  final int id;
  final String name;
  final String? imageUrl;

  /// `languageV2` of a voice actor.
  final String? language;

  /// Favourites of a character (asked for the cast only, the full cast page shows them).
  final int? favourites;

  const AnilistMediaPerson({required this.id, required this.name, this.imageUrl, this.language, this.favourites});

  static const String fields = 'id name { userPreferred } image { medium }';

  /// [fields] plus the favourites, for the characters.
  static const String characterFields = '$fields favourites';

  static AnilistMediaPerson? fromJson(Object? json) {
    if (json is! Map || json['id'] is! num) return null;
    final name = json['name'];
    final image = json['image'];
    return AnilistMediaPerson(
      id: anilistInt(json['id']),
      name: name is Map ? anilistText(name['userPreferred']) ?? '' : '',
      imageUrl: image is Map ? anilistText(image['medium']) : null,
      language: anilistText(json['languageV2']),
      favourites: anilistIntOrNull(json['favourites']),
    );
  }
}

/// A character of a title: role (`MAIN`, `SUPPORTING`, `BACKGROUND`) and its voice actors:
/// the Japanese one on the title page, every language on the full cast (Japanese first, then
/// the others in AniList's order).
@immutable
class AnilistCastEdge {
  final AnilistMediaPerson character;
  final String? role;
  final List<AnilistMediaPerson> voiceActors;

  const AnilistCastEdge({required this.character, this.role, this.voiceActors = const []});

  static AnilistCastEdge? fromJson(Map<String, dynamic> json) {
    final character = AnilistMediaPerson.fromJson(json['node']);
    if (character == null) return null;
    final actors = [
      for (final v in _maps(json['voiceActors']))
        if (AnilistMediaPerson.fromJson(v) case final p?) p,
    ];
    bool japanese(AnilistMediaPerson p) => p.language?.toUpperCase() == 'JAPANESE';
    return AnilistCastEdge(
      character: character,
      role: anilistText(json['role']),
      voiceActors: actors.length < 2 || actors.every(japanese)
          ? actors
          : [...actors.where(japanese), ...actors.where((p) => !japanese(p))],
    );
  }
}

/// A staff member of a title and their role ("Director", "Original Creator").
@immutable
class AnilistStaffEdge {
  final AnilistMediaPerson person;
  final String? role;
  const AnilistStaffEdge({required this.person, this.role});

  static AnilistStaffEdge? fromJson(Map<String, dynamic> json) {
    final person = AnilistMediaPerson.fromJson(json['node']);
    return person == null ? null : AnilistStaffEdge(person: person, role: anilistText(json['role']));
  }
}

/// A ranking of a title (`#1 Highest rated all time`, `#3 Most popular 2023`).
@immutable
class AnilistRanking {
  final int rank;

  /// `RATED` or `POPULAR`.
  final String type;
  final String? format;
  final int? year;
  final String? season;
  final bool allTime;

  const AnilistRanking({
    required this.rank,
    required this.type,
    this.format,
    this.year,
    this.season,
    this.allTime = false,
  });

  bool get rated => type == 'RATED';

  /// All time first, then by year, then by season: the order the header picks from.
  int get scope => allTime ? 0 : (season == null ? 1 : 2);
}

/// A tag of a title: rank % (how much it applies), category and spoiler flags.
@immutable
class AnilistMediaTag {
  final int id;
  final String name;
  final String? description;
  final String? category;
  final int rank;
  final bool spoiler;
  final bool adult;

  const AnilistMediaTag({
    required this.id,
    required this.name,
    this.description,
    this.category,
    this.rank = 0,
    this.spoiler = false,
    this.adult = false,
  });
}

/// A link of a title (`externalLinks`): streaming site, official page, social account.
@immutable
class AnilistExternalLink {
  final String site;
  final String url;

  /// `INFO`, `STREAMING` or `SOCIAL`.
  final String? type;
  final String? language;

  /// The site's brand colour (`#F88B24`) and icon (a picture URL).
  final String? color;
  final String? icon;
  final String? notes;

  const AnilistExternalLink({
    required this.site,
    required this.url,
    this.type,
    this.language,
    this.color,
    this.icon,
    this.notes,
  });

  bool get streaming => type == 'STREAMING';
}

/// An official episode of a streaming site (`streamingEpisodes`).
@immutable
class AnilistStreamingEpisode {
  final String title;
  final String? thumbnail;
  final String url;
  final String? site;
  const AnilistStreamingEpisode({required this.title, required this.url, this.thumbnail, this.site});

  /// The episode number written in the title ("Episode 7 - …"), null when there is none.
  int? get number {
    final m = RegExp(r'(?:Episode|Ep\.?|#)\s*(\d+)', caseSensitive: false).firstMatch(title);
    return m == null ? null : int.tryParse(m.group(1)!);
  }
}

/// A studio of a title; [main] = the animation studio, else a producer.
@immutable
class AnilistMediaStudio {
  final int id;
  final String name;
  final bool main;
  const AnilistMediaStudio({required this.id, required this.name, this.main = false});
}

/// A related title and how it relates (`relationType(version: 2)`: `SEQUEL`, `PREQUEL`…).
@immutable
class AnilistRelation {
  final String type;
  final AnilistTitleRef media;
  const AnilistRelation({required this.type, required this.media});

  /// Prequels and sequels first (AniHyou, Dartotsu), then the source, then the rest.
  int get order => switch (type) {
        'PREQUEL' => 0,
        'SEQUEL' => 1,
        'PARENT' => 2,
        'SOURCE' => 3,
        'ADAPTATION' => 4,
        'SIDE_STORY' => 5,
        _ => 10,
      };
}

/// A recommendation of a title: its community rating and the signed-in user's vote.
@immutable
class AnilistRecommendation {
  final int id;
  final int rating;
  final AnilistRecommendationVote userRating;
  final AnilistTitleRef media;

  const AnilistRecommendation({
    required this.id,
    required this.rating,
    required this.media,
    this.userRating = AnilistRecommendationVote.none,
  });

  static const String fields = 'id rating userRating mediaRecommendation { ${AnilistTitleRef.fields} }';

  static AnilistRecommendation? fromJson(Map<String, dynamic> json) {
    final media = AnilistTitleRef.fromJson(json['mediaRecommendation']);
    if (media == null) return null;
    return AnilistRecommendation(
      id: anilistInt(json['id']),
      rating: anilistInt(json['rating']),
      media: media,
      userRating: voteOf(json['userRating']),
    );
  }

  static AnilistRecommendationVote voteOf(Object? value) =>
      AnilistRecommendationVote.values.where((v) => v.value == value).firstOrNull ?? AnilistRecommendationVote.none;

  /// This recommendation once the user voted [vote]: the rating moves by the difference.
  AnilistRecommendation voted(AnilistRecommendationVote vote) {
    int weight(AnilistRecommendationVote v) => switch (v) {
          AnilistRecommendationVote.up => 1,
          AnilistRecommendationVote.down => -1,
          AnilistRecommendationVote.none => 0,
        };
    return AnilistRecommendation(
      id: id,
      rating: rating - weight(userRating) + weight(vote),
      media: media,
      userRating: vote,
    );
  }
}

/// One day (or episode) of a title's activity on AniList (`trends`).
@immutable
class AnilistTrend {
  final DateTime date;
  final int trending;
  final int? averageScore;
  final int? popularity;
  final int? inProgress;
  final int? episode;
  const AnilistTrend({
    required this.date,
    this.trending = 0,
    this.averageScore,
    this.popularity,
    this.inProgress,
    this.episode,
  });
}

/// A followed user's entry on the title, with their own score format.
@immutable
class AnilistFollowingEntry {
  final AnilistSocialUser user;
  final String? status;
  final int progress;

  /// 0-100, 0 = not scored.
  final int scoreRaw;
  final AnilistScoreFormat scoreFormat;

  const AnilistFollowingEntry({
    required this.user,
    this.status,
    this.progress = 0,
    this.scoreRaw = 0,
    this.scoreFormat = AnilistScoreFormat.point10,
  });
}

/// The trailer of a title (YouTube or Dailymotion).
@immutable
class AnilistTrailer {
  final String id;
  final String site;
  final String? thumbnail;
  const AnilistTrailer({required this.id, required this.site, this.thumbnail});

  String get url =>
      site == 'dailymotion' ? 'https://www.dailymotion.com/video/$id' : 'https://www.youtube.com/watch?v=$id';
}

/// Everything the AniList title page shows, read in one request (`Media(id)`, plus the
/// user's list settings, the followed users' entries and the first threads when signed in).
@immutable
class AnilistMediaDetail {
  final int id;
  final int? malId;

  /// `anime` or `manga`.
  final String category;
  final String? format;
  final String? status;
  final String siteUrl;
  final bool isAdult;

  final String title;
  final String? romaji;
  final String? english;
  final String? native;
  final List<String> synonyms;
  final String? hashtag;

  /// AniList HTML (`asHtml: true`).
  final String? description;

  final String? season;
  final int? seasonYear;

  /// `yyyy-MM-dd`, `yyyy-MM` or `yyyy`.
  final String? startDate;
  final String? endDate;
  final int? episodes;

  /// Minutes per episode.
  final int? duration;
  final int? chapters;
  final int? volumes;
  final String? source;
  final String? country;
  final bool? isLicensed;
  final List<String> genres;

  /// 0-100.
  final int? weightedScore;
  final int? meanScore;
  final int popularity;
  final int favourites;
  final int trending;
  final bool isFavourite;

  final String? bannerUrl;
  final String? coverUrl;
  final String? coverLargeUrl;

  /// `coverImage.color` (`#e4a15d`), the page accent.
  final String? coverColor;
  final AnilistTrailer? trailer;

  final int? nextEpisode;
  final DateTime? nextAiringAt;
  final List<({int episode, DateTime at})> upcoming;

  /// The episodes already aired with their date (`airingSchedule(notYetAired: false)`, the
  /// first 50).
  final List<({int episode, DateTime at})> aired;

  final List<AnilistRanking> rankings;

  /// Votes per score (10, 20, … 100) and entries per list status (`CURRENT`…).
  final Map<int, int> scoreDistribution;
  final Map<String, int> statusDistribution;
  final List<AnilistMediaTag> tags;
  final List<AnilistExternalLink> links;
  final List<AnilistStreamingEpisode> streamingEpisodes;
  final List<AnilistMediaStudio> studios;
  final List<AnilistStaffEdge> staff;
  final List<AnilistCastEdge> characters;
  final List<AnilistRelation> relations;
  final List<AnilistRecommendation> recommendations;
  final List<AnilistReview> reviews;
  final List<AnilistTrend> trends;

  /// The signed-in user's entry (null when signed out or not on the list) and list settings.
  final AnilistListEntry? entry;
  final AnilistListOptions? listOptions;
  final List<AnilistFollowingEntry> following;
  final List<AnilistThread> threads;
  final bool moreThreads;

  /// The title and its relations in the shape the watch order walks (`AnilistRelationsService`),
  /// so opening the watch order from the page does not ask the title again.
  final Map<String, dynamic>? walkRoot;

  /// AniList has more rows than the first page read with the page (`pageInfo.hasNextPage`).
  final bool moreStaff;
  final bool moreCharacters;
  final bool moreRecommendations;

  /// [aired] holds only the first [airedPerPage] episodes of a long show: the rest is read
  /// when the episodes are opened ([AnilistMediaDetailService.airedSchedule]).
  final bool moreAired;

  const AnilistMediaDetail({
    required this.id,
    required this.category,
    required this.title,
    required this.siteUrl,
    this.malId,
    this.format,
    this.status,
    this.isAdult = false,
    this.romaji,
    this.english,
    this.native,
    this.synonyms = const [],
    this.hashtag,
    this.description,
    this.season,
    this.seasonYear,
    this.startDate,
    this.endDate,
    this.episodes,
    this.duration,
    this.chapters,
    this.volumes,
    this.source,
    this.country,
    this.isLicensed,
    this.genres = const [],
    this.weightedScore,
    this.meanScore,
    this.popularity = 0,
    this.favourites = 0,
    this.trending = 0,
    this.isFavourite = false,
    this.bannerUrl,
    this.coverUrl,
    this.coverLargeUrl,
    this.coverColor,
    this.trailer,
    this.nextEpisode,
    this.nextAiringAt,
    this.upcoming = const [],
    this.aired = const [],
    this.rankings = const [],
    this.scoreDistribution = const {},
    this.statusDistribution = const {},
    this.tags = const [],
    this.links = const [],
    this.streamingEpisodes = const [],
    this.studios = const [],
    this.staff = const [],
    this.characters = const [],
    this.relations = const [],
    this.recommendations = const [],
    this.reviews = const [],
    this.trends = const [],
    this.entry,
    this.listOptions,
    this.following = const [],
    this.threads = const [],
    this.moreThreads = false,
    this.moreStaff = false,
    this.moreCharacters = false,
    this.moreRecommendations = false,
    this.moreAired = false,
    this.walkRoot,
  });

  bool get isAnime => category == 'anime';

  /// Episodes (anime) or chapters (manga); 0 when unknown.
  int get total => (isAnime ? episodes : chapters) ?? 0;

  /// Episodes aired and not yet seen: next episode - 1 - progress (Otraku's "N behind").
  int get behind {
    final e = entry;
    final next = nextEpisode;
    if (e == null || next == null || (e.status != 'CURRENT' && e.status != 'REPEATING')) return 0;
    final n = next - 1 - e.progress;
    return n > 0 ? n : 0;
  }

  /// The official episode after the user's progress, for "Continue watching".
  AnilistStreamingEpisode? get continueEpisode {
    final e = entry;
    if (e == null || !isAnime || streamingEpisodes.isEmpty) return null;
    if (e.status != 'CURRENT' && e.status != 'REPEATING' && e.status != 'PAUSED') return null;
    final want = e.progress + 1;
    for (final ep in streamingEpisodes) {
      if (ep.number == want) return ep;
    }
    return null;
  }

  /// Up to two rankings for the header: the best rated one and the best popular one,
  /// all time first.
  List<AnilistRanking> get topRankings {
    AnilistRanking? best(bool rated) {
      final of = rankings.where((r) => r.rated == rated).toList()
        ..sort((a, b) => a.scope != b.scope ? a.scope.compareTo(b.scope) : a.rank.compareTo(b.rank));
      return of.firstOrNull;
    }

    return [if (best(true) case final r?) r, if (best(false) case final r?) r];
  }

  /// Relations, prequels and sequels first.
  List<AnilistRelation> get sortedRelations => [...relations]..sort((a, b) => a.order.compareTo(b.order));

  AnilistMediaDetail copyWith({
    AnilistListEntry? entry,
    bool clearEntry = false,
    bool? isFavourite,
    int? favourites,
    List<AnilistRecommendation>? recommendations,
    List<({int episode, DateTime at})>? aired,
    bool? moreAired,
  }) =>
      AnilistMediaDetail(
        id: id,
        malId: malId,
        category: category,
        format: format,
        status: status,
        siteUrl: siteUrl,
        isAdult: isAdult,
        title: title,
        romaji: romaji,
        english: english,
        native: native,
        synonyms: synonyms,
        hashtag: hashtag,
        description: description,
        season: season,
        seasonYear: seasonYear,
        startDate: startDate,
        endDate: endDate,
        episodes: episodes,
        duration: duration,
        chapters: chapters,
        volumes: volumes,
        source: source,
        country: country,
        isLicensed: isLicensed,
        genres: genres,
        weightedScore: weightedScore,
        meanScore: meanScore,
        popularity: popularity,
        favourites: favourites ?? this.favourites,
        trending: trending,
        isFavourite: isFavourite ?? this.isFavourite,
        bannerUrl: bannerUrl,
        coverUrl: coverUrl,
        coverLargeUrl: coverLargeUrl,
        coverColor: coverColor,
        trailer: trailer,
        nextEpisode: nextEpisode,
        nextAiringAt: nextAiringAt,
        upcoming: upcoming,
        aired: aired ?? this.aired,
        rankings: rankings,
        scoreDistribution: scoreDistribution,
        statusDistribution: statusDistribution,
        tags: tags,
        links: links,
        streamingEpisodes: streamingEpisodes,
        studios: studios,
        staff: staff,
        characters: characters,
        relations: relations,
        recommendations: recommendations ?? this.recommendations,
        reviews: reviews,
        trends: trends,
        entry: clearEntry ? null : (entry ?? this.entry),
        listOptions: listOptions,
        following: following,
        threads: threads,
        moreThreads: moreThreads,
        moreStaff: moreStaff,
        moreCharacters: moreCharacters,
        moreRecommendations: moreRecommendations,
        moreAired: moreAired ?? this.moreAired,
        walkRoot: walkRoot,
      );

  /// Rows of the first page of the characters and the staff (their "View all" pages go on
  /// from there), of the recommendations and of the aired schedule.
  static const int peoplePerPage = 12;
  static const int recommendationsPerPage = 15;
  static const int airedPerPage = 50;

  /// What the watch order's walk reads of a related title beside [AnilistTitleRef.fields]:
  /// asked with the page, the walk starts from the page's relations instead of asking the
  /// title again ([walkRoot]).
  static const String walkNodeFields = 'episodes chapters duration isAdult startDate { year month day } '
      'title { romaji english native }';

  /// The `Media(id)` selection of the page. [characters] and [staff] are the first rows only
  /// (their tabs page on); `mediaListEntry` and `isFavourite` answer null / false anonymously.
  static const String fields = '''
    id idMal type format status(version: 2) siteUrl isAdult isFavourite
    title { romaji english native userPreferred } synonyms hashtag description(asHtml: true)
    season seasonYear startDate { year month day } endDate { year month day }
    episodes duration chapters volumes source(version: 3) countryOfOrigin isLicensed genres
    weightedScore meanScore popularity favourites trending
    bannerImage coverImage { extraLarge large color }
    trailer { id site thumbnail }
    nextAiringEpisode { episode airingAt }
    airingSchedule(notYetAired: true, perPage: 10) { nodes { episode airingAt } }
    aired: airingSchedule(notYetAired: false, perPage: $airedPerPage) { pageInfo { hasNextPage } nodes { episode airingAt } }
    rankings { rank type format year season allTime }
    stats { scoreDistribution { score amount } statusDistribution { status amount } }
    tags { id name description category rank isGeneralSpoiler isMediaSpoiler isAdult }
    externalLinks { site url type language color icon notes }
    streamingEpisodes { title thumbnail url site }
    studios { edges { isMain node { id name } } }
    staff(perPage: $peoplePerPage, sort: [RELEVANCE, ID]) { pageInfo { hasNextPage }
      edges { role node { ${AnilistMediaPerson.fields} } } }
    characters(perPage: $peoplePerPage, sort: [ROLE, RELEVANCE, ID]) { pageInfo { hasNextPage } edges { role
      node { ${AnilistMediaPerson.characterFields} }
      voiceActors(language: JAPANESE, sort: [RELEVANCE, ID]) { ${AnilistMediaPerson.fields} languageV2 } } }
    relations { edges { relationType(version: 2) node { ${AnilistTitleRef.fields} $walkNodeFields } } }
    recommendations(perPage: $recommendationsPerPage, sort: [RATING_DESC, ID]) { pageInfo { hasNextPage }
      nodes { ${AnilistRecommendation.fields} } }
    reviews(perPage: 5, sort: [RATING_DESC, ID]) { nodes {
      id summary score rating ratingAmount private createdAt updatedAt user { ${AnilistSocialUser.fields} } } }
    trends(perPage: 30, sort: DATE_DESC) { nodes { date trending averageScore popularity inProgress episode } }
    mediaListEntry { ${AnilistListWrite.entryFields} }
  ''';

  static AnilistMediaDetail fromJson(
    Map<String, dynamic> json, {
    Map<String, dynamic>? viewer,
    Map<String, dynamic>? following,
    Map<String, dynamic>? threads,
  }) {
    final category = json['type'] == 'MANGA' ? 'manga' : 'anime';
    final isAnime = category == 'anime';
    final titles = json['title'];
    String? title(String key) => titles is Map ? anilistText(titles[key]) : null;
    final cover = json['coverImage'];
    final trailer = json['trailer'];
    final next = json['nextAiringEpisode'];
    final stats = json['stats'];
    final entryJson = json['mediaListEntry'];
    final id = anilistInt(json['id']);
    final format = anilistText(json['format']);
    final mainTitle = title('userPreferred') ?? title('romaji') ?? title('english') ?? title('native') ?? '';

    final options = viewer?['mediaListOptions'];
    return AnilistMediaDetail(
      id: id,
      malId: anilistIntOrNull(json['idMal']),
      category: category,
      format: format,
      status: anilistText(json['status']),
      siteUrl: anilistText(json['siteUrl']) ?? 'https://anilist.co/$category/$id',
      isAdult: json['isAdult'] == true,
      title: mainTitle,
      romaji: title('romaji'),
      english: title('english'),
      native: title('native'),
      synonyms: [
        for (final s in (json['synonyms'] as List? ?? const []))
          if (anilistText(s) case final t?) t,
      ],
      hashtag: anilistText(json['hashtag']),
      description: anilistText(json['description']),
      season: anilistText(json['season']),
      seasonYear: anilistIntOrNull(json['seasonYear']),
      startDate: SyncDates.fromFuzzy(json['startDate']),
      endDate: SyncDates.fromFuzzy(json['endDate']),
      episodes: anilistIntOrNull(json['episodes']),
      duration: anilistIntOrNull(json['duration']),
      chapters: anilistIntOrNull(json['chapters']),
      volumes: anilistIntOrNull(json['volumes']),
      source: anilistText(json['source']),
      country: anilistText(json['countryOfOrigin']),
      isLicensed: json['isLicensed'] is bool ? json['isLicensed'] as bool : null,
      genres: [
        for (final g in (json['genres'] as List? ?? const []))
          if (anilistText(g) case final t?) t,
      ],
      weightedScore: _positive(json['weightedScore']) ?? _positive(json['averageScore']),
      meanScore: _positive(json['meanScore']),
      popularity: anilistInt(json['popularity']),
      favourites: anilistInt(json['favourites']),
      trending: anilistInt(json['trending']),
      isFavourite: json['isFavourite'] == true,
      bannerUrl: anilistText(json['bannerImage']),
      coverUrl: cover is Map ? anilistText(cover['large']) ?? anilistText(cover['extraLarge']) : null,
      coverLargeUrl: cover is Map ? anilistText(cover['extraLarge']) ?? anilistText(cover['large']) : null,
      coverColor: cover is Map ? anilistText(cover['color']) : null,
      trailer: trailer is Map && anilistText(trailer['id']) != null
          ? AnilistTrailer(
              id: anilistText(trailer['id'])!,
              site: anilistText(trailer['site']) ?? 'youtube',
              thumbnail: anilistText(trailer['thumbnail']),
            )
          : null,
      nextEpisode: next is Map ? anilistIntOrNull(next['episode']) : null,
      nextAiringAt: next is Map ? _time(next['airingAt']) : null,
      upcoming: [
        for (final n in _nodes(json['airingSchedule']))
          if (_time(n['airingAt']) case final at?) (episode: anilistInt(n['episode']), at: at),
      ],
      aired: [
        for (final n in _nodes(json['aired']))
          if (_time(n['airingAt']) case final at?) (episode: anilistInt(n['episode']), at: at),
      ],
      rankings: [
        for (final r in _maps(json['rankings']))
          if (r['rank'] is num && r['type'] is String)
            AnilistRanking(
              rank: anilistInt(r['rank']),
              type: r['type'] as String,
              format: anilistText(r['format']),
              year: anilistIntOrNull(r['year']),
              season: anilistText(r['season']),
              allTime: r['allTime'] == true,
            ),
      ],
      scoreDistribution: {
        if (stats is Map)
          for (final s in _maps(stats['scoreDistribution']))
            if (s['score'] is num) anilistInt(s['score']): anilistInt(s['amount']),
      },
      statusDistribution: {
        if (stats is Map)
          for (final s in _maps(stats['statusDistribution']))
            if (s['status'] is String) s['status'] as String: anilistInt(s['amount']),
      },
      tags: [
        for (final t in _maps(json['tags']))
          if (anilistText(t['name']) case final name?)
            AnilistMediaTag(
              id: anilistInt(t['id']),
              name: name,
              description: anilistText(t['description']),
              category: anilistText(t['category']),
              rank: anilistInt(t['rank']),
              spoiler: t['isMediaSpoiler'] == true || t['isGeneralSpoiler'] == true,
              adult: t['isAdult'] == true,
            ),
      ],
      links: [
        for (final l in _maps(json['externalLinks']))
          if (anilistText(l['site']) case final site?)
            if (anilistText(l['url']) case final url?)
              AnilistExternalLink(
                site: site,
                url: url,
                type: anilistText(l['type']),
                language: anilistText(l['language']),
                color: anilistText(l['color']),
                icon: anilistText(l['icon']),
                notes: anilistText(l['notes']),
              ),
      ],
      streamingEpisodes: [
        for (final e in _maps(json['streamingEpisodes']))
          if (anilistText(e['url']) case final url?)
            AnilistStreamingEpisode(
              title: anilistText(e['title']) ?? '',
              url: url,
              thumbnail: anilistText(e['thumbnail']),
              site: anilistText(e['site']),
            ),
      ],
      studios: [
        for (final e in _edges(json['studios']))
          if (e['node'] is Map && (e['node'] as Map)['id'] is num)
            AnilistMediaStudio(
              id: anilistInt((e['node'] as Map)['id']),
              name: anilistText((e['node'] as Map)['name']) ?? '',
              main: e['isMain'] == true,
            ),
      ],
      staff: [
        for (final e in _edges(json['staff']))
          if (AnilistStaffEdge.fromJson(e) case final s?) s,
      ],
      characters: [
        for (final e in _edges(json['characters']))
          if (AnilistCastEdge.fromJson(e) case final c?) c,
      ],
      relations: [
        for (final e in _edges(json['relations']))
          if (AnilistTitleRef.fromJson(e['node']) case final m?)
            AnilistRelation(type: anilistText(e['relationType']) ?? 'OTHER', media: m),
      ],
      recommendations: [
        for (final n in _nodes(json['recommendations']))
          if (AnilistRecommendation.fromJson(n) case final r?) r,
      ],
      reviews: [
        for (final n in _nodes(json['reviews']))
          if (AnilistReview.fromJson(n) case final r?) r,
      ],
      trends: [
        for (final n in _nodes(json['trends']))
          if (_time(n['date']) case final date?)
            AnilistTrend(
              date: date,
              trending: anilistInt(n['trending']),
              averageScore: _positive(n['averageScore']),
              popularity: anilistIntOrNull(n['popularity']),
              inProgress: anilistIntOrNull(n['inProgress']),
              episode: anilistIntOrNull(n['episode']),
            ),
      ],
      entry: entryJson is Map
          ? AnilistListEntry.fromJson(entryJson, category: category, mediaId: id, format: format)
          : null,
      listOptions: options is Map ? AnilistListOptions.fromJson(options, isAnime: isAnime) : null,
      following: [
        for (final f in (following == null ? const <Map<String, dynamic>>[] : _maps(following['mediaList'])))
          if (AnilistSocialUser.fromJson(f['user']) case final user?)
            AnilistFollowingEntry(
              user: user,
              status: anilistText(f['status']),
              progress: anilistInt(f['progress']),
              scoreRaw: anilistInt(f['scoreRaw']).clamp(0, 100),
              scoreFormat: AnilistScoreFormat.parse((f['user'] as Map)['mediaListOptions'] is Map
                  ? ((f['user'] as Map)['mediaListOptions'] as Map)['scoreFormat']
                  : null),
            ),
      ],
      threads: [
        for (final t in (threads == null ? const <Map<String, dynamic>>[] : _maps(threads['threads'])))
          if (t['id'] is num) AnilistThread.fromJson(t),
      ],
      moreThreads: anilistHasNextPage(threads),
      moreStaff: anilistHasNextPage(json['staff']),
      moreCharacters: anilistHasNextPage(json['characters']),
      moreRecommendations: anilistHasNextPage(json['recommendations']),
      moreAired: anilistHasNextPage(json['aired']),
      walkRoot: {
        for (final k in const [
          'id', 'type', 'format', 'status', 'episodes', 'chapters', 'duration', 'isAdult', 'startDate', //
          'title', 'coverImage', 'relations',
        ])
          k: json[k],
      },
    );
  }

  static int? _positive(Object? v) => v is num && v > 0 ? v.toInt() : null;
}

/// A title as the AniList editor edits it: totals, the user's entry and list settings.
@immutable
class AnilistEditTarget {
  final int id;
  final int? malId;
  final String category;
  final String title;
  final String? coverUrl;
  final String? format;
  final int total;
  final int totalVolumes;
  final AnilistListEntry? entry;
  final AnilistListOptions options;

  const AnilistEditTarget({
    required this.id,
    required this.category,
    required this.title,
    this.malId,
    this.coverUrl,
    this.format,
    this.total = 0,
    this.totalVolumes = 0,
    this.entry,
    this.options = const AnilistListOptions(),
  });

  factory AnilistEditTarget.of(AnilistMediaDetail d) => AnilistEditTarget(
        id: d.id,
        malId: d.malId,
        category: d.category,
        title: d.title,
        coverUrl: d.coverUrl,
        format: d.format,
        total: d.total,
        totalVolumes: d.volumes ?? 0,
        entry: d.entry,
        options: d.listOptions ?? const AnilistListOptions(),
      );
}

/// A page of a title's characters or staff.
@immutable
class AnilistPeoplePage<T> {
  final List<T> items;
  final bool hasNext;
  const AnilistPeoplePage(this.items, {required this.hasNext});
}

/// Reads the AniList title page: the whole first screen in one request (aliases, one
/// rate-limit token), kept [ttl] (30 minutes) per title, user, adult setting and title
/// language, so coming back to a title sends nothing. Concurrent asks share one request.
/// The parts read later (recent activity, the full cast with every voice actor, the next
/// pages of the characters, staff and recommendations, the rest of a long schedule) are kept the same
/// way ([remember]). Every read is public; signed in, the token adds the user's entry,
/// favourite, list settings, votes and the followed users' entries.
class AnilistMediaDetailService {
  AnilistMediaDetailService({
    AnilistGraphql? client,
    bool? signedIn,
    String Function()? userScope,
    bool Function()? adultScope,
    String Function()? titleLang,
    int maxCacheEntries = defaultMaxCacheEntries,
    this.ttl = const Duration(minutes: 30),
    DateTime Function()? clock,
    AnilistDiskCache? disk,
  })  : _client = client,
        _disk = disk,
        _signedIn = signedIn,
        _userScope = userScope,
        _adultScope = adultScope,
        _titleLang = titleLang,
        _maxCacheEntries = maxCacheEntries,
        _clock = clock ?? DateTime.now {
    _ensureRegistered();
  }

  static const int defaultMaxCacheEntries = 60;

  /// The service the page uses; tests replace it.
  static AnilistMediaDetailService instance = AnilistMediaDetailService();

  static void _clearSingleton() => instance.clear();

  static void _ensureRegistered() => SessionScopedCaches.register(AccountType.anilist, _clearSingleton);

  final AnilistGraphql? _client;
  final bool? _signedIn;
  final String Function()? _userScope;
  final bool Function()? _adultScope;
  final String Function()? _titleLang;
  final int _maxCacheEntries;
  final DateTime Function() _clock;
  final Duration ttl;
  final AnilistDiskCache? _disk;
  AnilistGraphql get _gql => _client ?? AnilistGraphql.instance;
  AnilistDiskCache get _store => _disk ?? AnilistDiskCache.instance;

  bool get signedIn => _signedIn ?? UserAnilistV2.instance.status == AuthStatus.AUTHENTICATED;

  final Map<String, ({DateTime at, AnilistMediaDetail value})> _cache = {};
  final Map<String, Future<AnilistMediaDetail?>> _inflight = {};
  final Map<String, ({DateTime at, Object? value})> _memo = {};
  final Map<String, Future<Object?>> _memoInflight = {};
  int _epoch = 0;

  /// Requests this service sent.
  @visibleForTesting
  int requests = 0;

  String _scopeKey() {
    final user =
        _userScope?.call() ?? (signedIn ? 'u:${(UserAnilistV2.instance.username ?? '').toLowerCase()}' : 'anon');
    final adult = _adultScope?.call() ?? Preferences.general.nsfw;
    final lang = _titleLang?.call() ?? Preferences.general.preferredTitle.name;
    return '$user|${adult ? 1 : 0}|$lang';
  }

  String _cacheKey(int id) => '$id|${_scopeKey()}';

  /// The kept page of [id], if any (shown at once while it reloads).
  AnilistMediaDetail? peek(int id) {
    final key = _cacheKey(id);
    final hit = _cache[key];
    if (hit == null) return null;
    _cache.remove(key);
    _cache[key] = hit;
    return hit.value;
  }

  /// The kept page of [id] while it is fresh (younger than [ttl]): what an open shows without
  /// asking anything.
  AnilistMediaDetail? peekFresh(int id) {
    final hit = _cache[_cacheKey(id)];
    if (hit == null || _clock().difference(hit.at) >= ttl) return null;
    return hit.value;
  }

  /// Keeps [detail] so the next open shows it. After a write ([fresh] false) the page keeps
  /// the age of its read: an edit does not make the rest of the page look newer.
  void keep(AnilistMediaDetail detail, {bool fresh = false, DateTime? at}) {
    _ensureRegistered();
    final key = _cacheKey(detail.id);
    final old = _cache.remove(key);
    _cache[key] = (at: at ?? (fresh || old == null ? _clock() : old.at), value: detail);
    // An edit (or a newer entry from the list): the saved answer is older than the page.
    if (!fresh) unawaited(_store.forget(_diskKey(detail.id)));
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  /// Forgets all cached media detail pages (sign-out, account switch, settings save).
  void clear() {
    _epoch++;
    _cache.clear();
    _inflight.clear();
    _memo.clear();
    _memoInflight.clear();
  }

  /// Forgets what is kept of title [id] (pull to refresh): the page and its later parts.
  void invalidate(int id) {
    _cache.remove(_cacheKey(id));
    unawaited(_store.forget(_diskKey(id)));
    final scope = _scopeKey();
    _memo.removeWhere((k, _) => k.startsWith('$id|') && k.endsWith('|$scope'));
  }

  /// The answer of [load] kept [ttl] under [key] (per title: start it with `'$id|'`) and the
  /// user's scope; concurrent asks share one load, a failure is not kept, [force] asks again.
  Future<T> remember<T>(String key, Future<T> Function() load, {bool force = false}) {
    _ensureRegistered();
    final k = '$key|${_scopeKey()}';
    if (!force) {
      final hit = _memo[k];
      if (hit != null && _clock().difference(hit.at) < ttl && hit.value is T) {
        return Future.value(hit.value as T);
      }
      final running = _memoInflight[k];
      if (running != null) return running.then((v) => v as T);
    }
    final epoch = _epoch;
    final future = load();
    _memoInflight[k] = future;
    future.then((value) {
      if (epoch == _epoch) _memo[k] = (at: _clock(), value: value);
    }, onError: (Object _) {}).whenComplete(() {
      if (identical(_memoInflight[k], future)) _memoInflight.remove(k);
    }).ignore();
    return future;
  }

  /// The kept answer of [key] while fresh, without asking.
  T? recall<T>(String key) {
    final hit = _memo['$key|${_scopeKey()}'];
    if (hit == null || _clock().difference(hit.at) >= ttl) return null;
    final v = hit.value;
    return v is T ? v : null;
  }

  /// Drops the kept [key] (a vote changed a kept recommendations page).
  void forget(String keyPrefix) {
    _memo.removeWhere((k, _) => k.startsWith(keyPrefix));
  }

  /// The page and size that continue a list after [offset] rows read with pages of another
  /// size: the largest size up to [max] that divides [offset] (AniList pages by number, so a
  /// page must start exactly at [offset]). From 12 rows: 12, then 24, then 48 per page.
  static ({int page, int perPage}) alignedPage(int offset, {int max = 50, int first = 25}) {
    if (offset <= 0) return (page: 1, perPage: first);
    for (var p = max; p > 1; p--) {
      if (offset % p == 0) return (page: offset ~/ p + 1, perPage: p);
    }
    return (page: offset + 1, perPage: 1);
  }

  static const String _viewer = 'Viewer { id mediaListOptions { scoreFormat rowOrder '
      'animeList { ${AnilistViewer.listFields} } mangaList { ${AnilistViewer.listFields} } } }';
  static const String _following = r'Page(perPage: 25) { mediaList(mediaId: $id, '
      'isFollowing: true, sort: UPDATED_TIME_DESC) { status progress '
      'scoreRaw: score(format: POINT_100) user { id name avatar { medium } '
      'mediaListOptions { scoreFormat } } } }';
  static const String _threads = r'Page(perPage: 5) { pageInfo { hasNextPage } '
      r'threads(mediaCategoryId: $id, sort: [IS_STICKY, REPLIED_AT_DESC]) { '
      'id title replyCount viewCount likeCount isSticky isLocked repliedAt createdAt '
      'user { name avatar { medium } } categories { id name } } }';

  /// The page of title [id]; null when AniList has no such title (or hides it).
  Future<AnilistMediaDetail?> detail(int id, {bool force = false}) {
    final key = _cacheKey(id);
    final hit = _cache[key];
    if (!force) {
      if (hit != null && _clock().difference(hit.at) < ttl) {
        _cache.remove(key);
        _cache[key] = hit;
        return Future.value(hit.value);
      }
      final running = _inflight[key];
      if (running != null) return running;
    }
    final future = _detail(id, force: force);
    _inflight[key] = future;
    future.whenComplete(() {
      if (identical(_inflight[key], future)) _inflight.remove(key);
    }).ignore();
    return future;
  }

  /// The key of title [id]'s saved answer: the memory key (title, user, adult, language).
  String _diskKey(int id) => 'detail:${_cacheKey(id)}';

  Future<AnilistMediaDetail?> _detail(int id, {bool force = false}) async {
    final epoch = _epoch;
    var partial = false;
    // AniList's raw answer is kept on the device [ttl] like the page in memory: a restart
    // within it opens the page without a request.
    final read = await _store.rawOr(
      _diskKey(id),
      maxAge: ttl,
      force: force,
      clock: _clock,
      keep: (json) => !partial && json is Map && json['media'] is Map,
      fetch: () async {
        AnilistBatch result;
        try {
          result = await _read(id, auth: signedIn);
        } on AnilistSessionExpired {
          // A dead session must not hide a public page: read it anonymously (not kept: the
          // user's parts are missing).
          partial = signedIn;
          result = await _read(id, auth: false);
        }
        if (result['media'] == null) {
          final error = result.errors['media'];
          if (error == null || error.statusCode == 404) return null;
          throw error;
        }
        return result.data;
      },
    );
    final json = read.json;
    if (json is! Map) return null;
    Map<String, dynamic>? part(String name) {
      final v = json[name];
      return v is Map<String, dynamic> ? v : null;
    }

    final media = part('media');
    if (media == null) return null;
    final found = await parse(
      media,
      viewer: part('viewer'),
      following: part('following'),
      threads: part('threads'),
    );
    if (epoch == _epoch) keep(found, fresh: true, at: read.at);
    return found;
  }

  /// Rows above which the page is parsed off the UI isolate (a long show's episodes, tags,
  /// schedule): below it, a copy to another isolate costs more than the parse.
  static const int isolateParseRows = 400;

  /// Rows of the lists of [media] (what the parse walks).
  static int rowsOf(Map<String, dynamic> media) {
    int count(Object? v) => v is List ? v.length : 0;
    int connection(Object? c) => c is Map ? count(c['edges']) + count(c['nodes']) : 0;
    return count(media['streamingEpisodes']) +
        count(media['tags']) +
        count(media['externalLinks']) +
        count(media['rankings']) +
        connection(media['airingSchedule']) +
        connection(media['aired']) +
        connection(media['characters']) * 2 +
        connection(media['staff']) +
        connection(media['relations']) +
        connection(media['recommendations']) +
        connection(media['reviews']) +
        connection(media['trends']);
  }

  /// [AnilistMediaDetail.fromJson], in another isolate when the answer is large.
  static Future<AnilistMediaDetail> parse(
    Map<String, dynamic> media, {
    Map<String, dynamic>? viewer,
    Map<String, dynamic>? following,
    Map<String, dynamic>? threads,
  }) async {
    if (rowsOf(media) < isolateParseRows) {
      return AnilistMediaDetail.fromJson(media, viewer: viewer, following: following, threads: threads);
    }
    return compute(_parseJob, (media, viewer, following, threads));
  }

  static AnilistMediaDetail _parseJob(
          (Map<String, dynamic>, Map<String, dynamic>?, Map<String, dynamic>?, Map<String, dynamic>?) job) =>
      AnilistMediaDetail.fromJson(job.$1, viewer: job.$2, following: job.$3, threads: job.$4);

  Future<AnilistBatch> _read(int id, {required bool auth}) {
    requests++;
    return _gql.batch({
      'media': 'Media(id: \$id) { ${AnilistMediaDetail.fields} }',
      if (auth) 'viewer': _viewer,
      if (auth) 'following': _following,
      'threads': _threads,
    }, variables: {
      'id': GqlVar('Int', id)
    }, auth: auth);
  }

  /// What the AniList editor needs for title [id] (signed in): the title's totals, the
  /// user's whole entry and their list settings, in one request. For editors opened outside
  /// the page (search results).
  Future<AnilistEditTarget> editTarget(int id) async {
    final result = await _gql.batch({
      'media': 'Media(id: \$id) { id idMal type format episodes chapters volumes '
          'title { userPreferred } coverImage { large } '
          'mediaListEntry { ${AnilistListWrite.entryFields} } }',
      'viewer': _viewer,
    }, variables: {
      'id': GqlVar('Int', id)
    }, auth: true);
    final media = result.require('media');
    final d = AnilistMediaDetail.fromJson(media, viewer: result['viewer']);
    return AnilistEditTarget.of(d);
  }

  /// A page of the characters of title [id] with every voice actor (no `language` argument:
  /// AniList gives all the languages in the one request, each with its `languageV2`);
  /// kept like the page, so reopening the full cast sends nothing.
  Future<AnilistPeoplePage<AnilistCastEdge>> characters(int id, {int page = 1, int perPage = 25, bool force = false}) =>
      remember('$id|cast|$page|$perPage', () => _characters(id, page: page, perPage: perPage), force: force);

  /// The kept [characters] page, without asking (null when not read in this session).
  AnilistPeoplePage<AnilistCastEdge>? peekCharacters(int id, {int page = 1, int perPage = 25}) =>
      recall<AnilistPeoplePage<AnilistCastEdge>>('$id|cast|$page|$perPage');

  Future<AnilistPeoplePage<AnilistCastEdge>> _characters(int id, {required int page, required int perPage}) async {
    requests++;
    final data = await _gql.query('''
      query (\$id: Int, \$page: Int, \$perPage: Int) {
        Media(id: \$id) { characters(page: \$page, perPage: \$perPage, sort: [ROLE, RELEVANCE, ID]) {
          pageInfo { hasNextPage }
          edges { role node { ${AnilistMediaPerson.characterFields} }
            voiceActors(sort: [RELEVANCE, ID]) { ${AnilistMediaPerson.fields} languageV2 } }
        } }
      }
    ''', variables: {'id': id, 'page': page, 'perPage': perPage});
    final connection = (data['Media'] as Map?)?['characters'];
    return AnilistPeoplePage(
      [
        for (final e in _edges(connection))
          if (AnilistCastEdge.fromJson(e) case final c?) c,
      ],
      hasNext: anilistHasNextPage(connection),
    );
  }

  /// A page of the staff of title [id]; kept like the page.
  Future<AnilistPeoplePage<AnilistStaffEdge>> staff(int id, {int page = 1, int perPage = 25, bool force = false}) =>
      remember('$id|staff|$page|$perPage', () => _staff(id, page: page, perPage: perPage), force: force);

  Future<AnilistPeoplePage<AnilistStaffEdge>> _staff(int id, {required int page, required int perPage}) async {
    requests++;
    final data = await _gql.query('''
      query (\$id: Int, \$page: Int, \$perPage: Int) {
        Media(id: \$id) { staff(page: \$page, perPage: \$perPage, sort: [RELEVANCE, ID]) {
          pageInfo { hasNextPage }
          edges { role node { ${AnilistMediaPerson.fields} } }
        } }
      }
    ''', variables: {'id': id, 'page': page, 'perPage': perPage});
    final connection = (data['Media'] as Map?)?['staff'];
    return AnilistPeoplePage(
      [
        for (final e in _edges(connection))
          if (AnilistStaffEdge.fromJson(e) case final s?) s,
      ],
      hasNext: anilistHasNextPage(connection),
    );
  }

  /// A page of the recommendations of title [id], the user's votes with the token; kept like
  /// the page (a vote drops the kept pages: [forgetRecommendations]).
  Future<AnilistPeoplePage<AnilistRecommendation>> recommendations(int id,
          {int page = 1, int perPage = 25, bool force = false}) =>
      remember('$id|recs|$page|$perPage', () => _recommendations(id, page: page, perPage: perPage), force: force);

  /// Forgets the kept recommendation pages of [id] (after a vote).
  void forgetRecommendations(int id) => forget('$id|recs|');

  Future<AnilistPeoplePage<AnilistRecommendation>> _recommendations(int id,
      {required int page, required int perPage}) async {
    requests++;
    final data = await _gql.query('''
      query (\$id: Int, \$page: Int, \$perPage: Int) {
        Media(id: \$id) { recommendations(page: \$page, perPage: \$perPage, sort: [RATING_DESC, ID]) {
          pageInfo { hasNextPage }
          nodes { ${AnilistRecommendation.fields} }
        } }
      }
    ''', variables: {'id': id, 'page': page, 'perPage': perPage}, auth: signedIn);
    final connection = (data['Media'] as Map?)?['recommendations'];
    return AnilistPeoplePage(
      [
        for (final n in _nodes(connection))
          if (AnilistRecommendation.fromJson(n) case final r?) r,
      ],
      hasNext: anilistHasNextPage(connection),
    );
  }

  /// Pages of the aired schedule read per request by [airedSchedule].
  static const int schedulePagesPerRequest = 5;

  /// Every aired episode of title [id] with its date (`Page.airingSchedules`, sorted by
  /// episode, 50 a page, [schedulePagesPerRequest] pages per request), for a long show whose
  /// page holds only the first [AnilistMediaDetail.airedPerPage]. Kept like the page.
  Future<List<({int episode, DateTime at})>> airedSchedule(int id, {int maxPages = 40}) =>
      remember('$id|aired', () async {
        final out = <({int episode, DateTime at})>[];
        var first = 1;
        while (first <= maxPages) {
          final pages = [for (var p = first; p < first + schedulePagesPerRequest && p <= maxPages; p++) p];
          requests++;
          final batch = await _gql.batch({
            for (final p in pages)
              'p$p': 'Page(page: $p, perPage: ${AnilistMediaDetail.airedPerPage}) { pageInfo { hasNextPage } '
                  'airingSchedules(mediaId: \$id, notYetAired: false, sort: EPISODE) { episode airingAt } }',
          }, variables: {
            'id': GqlVar('Int', id)
          });
          var more = false;
          for (final p in pages) {
            final page = batch.require('p$p');
            for (final n in _maps(page['airingSchedules'])) {
              if (_time(n['airingAt']) case final at?) out.add((episode: anilistInt(n['episode']), at: at));
            }
            more = anilistHasNextPage(page);
            if (!more) break;
          }
          if (!more) break;
          first += pages.length;
        }
        return List.unmodifiable(out);
      });

  /// Titles of [category] matching [search], for "Recommend a title".
  Future<List<AnilistTitleRef>> searchTitles(String search, {required String category}) async {
    final text = search.trim();
    if (text.isEmpty) return const [];
    final data = await _gql.query('''
      query (\$search: String, \$type: MediaType) {
        Page(perPage: 20) { media(search: \$search, type: \$type, sort: SEARCH_MATCH) { ${AnilistTitleRef.fields} } }
      }
    ''', variables: {'search': text, 'type': category == 'manga' ? 'MANGA' : 'ANIME'}, auth: signedIn);
    return [
      for (final m in _maps((data['Page'] as Map?)?['media']))
        if (AnilistTitleRef.fromJson(m) case final t?) t,
    ];
  }
}
