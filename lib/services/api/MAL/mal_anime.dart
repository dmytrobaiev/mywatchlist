import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart';

class MalAnime {
  final int id;
  final String title;
  final Picture? mainPicture;
  final AlternativeTitles? alternativeTitles;
  final String? startDate;
  final String? endDate;
  final String? synopsis;
  final double? mean;
  final int? rank;
  final int? popularity;
  final int? numListUsers;
  final int? numScoringUsers;
  final String? nsfw;
  final String? createdAt;
  final String? updatedAt;
  final String? mediaType;
  final String? status;
  final List<Genre>? genres;
  final MyListStatus? myListStatus;
  final int? numEpisodes;
  final Season? startSeason;
  final Broadcast? broadcast;
  final String? source;
  final int? averageEpisodeDuration;
  final String? rating;
  final List<Picture>? pictures;
  final String? background;
  final List<RelatedAnime>? relatedAnime;
  final List<RelatedManga>? relatedManga;
  final List<Recommendation>? recommendations;
  final List<Studio>? studios;
  final Statistics? statistics;
  final List<ThemeSong>? openingSongs;
  final List<ThemeSong>? endingSongs;
  // Manga-specific fields
  final int? numVolumes;
  final int? numChapters;
  final List<MalAuthor>? authors;
  final List<MalSerialization>? serialization;

  MalAnime({
    required this.id,
    required this.title,
    this.mainPicture,
    this.alternativeTitles,
    this.startDate,
    this.endDate,
    this.synopsis,
    this.mean,
    this.rank,
    this.popularity,
    this.numListUsers,
    this.numScoringUsers,
    this.nsfw,
    this.createdAt,
    this.updatedAt,
    this.mediaType,
    this.status,
    this.genres,
    this.myListStatus,
    this.numEpisodes,
    this.startSeason,
    this.broadcast,
    this.source,
    this.averageEpisodeDuration,
    this.rating,
    this.pictures,
    this.background,
    this.relatedAnime,
    this.relatedManga,
    this.recommendations,
    this.studios,
    this.statistics,
    this.openingSongs,
    this.endingSongs,
    this.numVolumes,
    this.numChapters,
    this.authors,
    this.serialization,
  });

  factory MalAnime.fromJson(Map<String, dynamic> json) {
    return MalAnime(
      id: json['id'],
      title: json['title'],
      mainPicture: json['main_picture'] != null
          ? Picture.fromJson(json['main_picture'])
          : null,
      alternativeTitles: json['alternative_titles'] != null
          ? AlternativeTitles.fromJson(json['alternative_titles'])
          : null,
      startDate: json['start_date'],
      endDate: json['end_date'],
      synopsis: json['synopsis'],
      mean: (json['mean'] as num?)?.toDouble(),
      rank: json['rank'],
      popularity: json['popularity'],
      numListUsers: json['num_list_users'],
      numScoringUsers: json['num_scoring_users'],
      nsfw: json['nsfw'],
      createdAt: json['created_at'],
      updatedAt: json['updated_at'],
      mediaType: json['media_type'],
      status: json['status'],
      genres: (json['genres'] as List<dynamic>?)
          ?.map((genre) => Genre.fromJson(genre))
          .toList(),
      myListStatus: json['my_list_status'] != null
          ? MyListStatus.fromJson(json['my_list_status'])
          : null,
      numEpisodes: json['num_episodes'],
      startSeason: json['start_season'] != null
          ? Season.fromJson(json['start_season'])
          : null,
      broadcast: json['broadcast'] != null
          ? Broadcast.fromJson(json['broadcast'])
          : null,
      source: json['source'],
      averageEpisodeDuration: json['average_episode_duration'],
      rating: json['rating'],
      pictures: (json['pictures'] as List<dynamic>?)
          ?.map((picture) => Picture.fromJson(picture))
          .toList(),
      background: json['background'],
      relatedAnime: (json['related_anime'] as List<dynamic>?)
          ?.map((anime) => RelatedAnime.fromJson(anime))
          .toList(),
      relatedManga: (json['related_manga'] as List<dynamic>?)
          ?.map((manga) => RelatedManga.fromJson(manga))
          .toList(),
      recommendations: (json['recommendations'] as List<dynamic>?)
          ?.map((recommendation) => Recommendation.fromJson(recommendation))
          .toList(),
      studios: (json['studios'] as List<dynamic>?)
          ?.map((studio) => Studio.fromJson(studio))
          .toList(),
      statistics: json['statistics'] != null
          ? Statistics.fromJson(json['statistics'])
          : null,
      openingSongs: List.from(json["opening_themes"] ?? [])
          .map((e) => ThemeSong.fromJson(e))
          .toList(),
      endingSongs: List.from(json["ending_themes"] ?? [])
          .map((e) => ThemeSong.fromJson(e))
          .toList(),
      numVolumes: json['num_volumes'],
      numChapters: json['num_chapters'],
      authors: (json['authors'] as List<dynamic>?)
          ?.map((a) => MalAuthor.fromJson(a))
          .toList(),
      serialization: (json['serialization'] as List<dynamic>?)
          ?.map((s) => MalSerialization.fromJson(s))
          .toList(),
    );
  }

  /// Factory from Jikan (`jikan-edge` or Jikan v4 / Tenrai) full anime/manga data.
  factory MalAnime.fromJikanFullById(Map<String, dynamic> json) {
    final sizes = jikanImageSizes(
      json['images'],
      fallbackImageUrl: jikanStr(json['imageUrl'] ?? json['image_url']),
    );
    final aired = jikanMap(json['aired'] ?? json['published']);
    final broadcast = jikanMap(json['broadcast']);
    final rawSynonyms = json['titleSynonyms'] ?? json['title_synonyms'];
    final rawSerials = json['serializations'] ?? json['serialization'];
    List<MalSerialization>? serializations;
    if (rawSerials is List) {
      serializations = rawSerials
          .whereType<Map>()
          .map((s) => MalSerialization(
                id: jikanInt(s['malId'] ?? s['mal_id']) ?? 0,
                name: s['name'] as String? ?? '',
              ))
          .toList();
    } else if (rawSerials is Map) {
      serializations = [
        MalSerialization(
          id: jikanInt(rawSerials['malId'] ?? rawSerials['mal_id']) ?? 0,
          name: rawSerials['name'] as String? ?? '',
        ),
      ];
    }

    return MalAnime(
      id: jikanInt(json['malId'] ?? json['mal_id']) ?? 0,
      title: json['title'] as String? ?? '',
      mainPicture: Picture(
        medium: sizes.medium ?? sizes.large ?? sizes.small,
        large: sizes.large ?? sizes.medium,
      ),
      alternativeTitles: AlternativeTitles(
        en: (json['titleEnglish'] ?? json['title_english']) as String?,
        ja: (json['titleJapanese'] ?? json['title_japanese']) as String?,
        synonyms: rawSynonyms is List ? rawSynonyms.map((e) => '$e').toList() : null,
      ),
      startDate: (aired?['from'] ?? json['startDate']) as String?,
      endDate: (aired?['to'] ?? json['endDate']) as String?,
      synopsis: json['synopsis'] as String?,
      mean: jikanDouble(json['score']),
      rank: jikanInt(json['rank']),
      popularity: jikanInt(json['popularity']),
      numListUsers: jikanInt(json['members']),
      numScoringUsers: jikanInt(json['scoredBy'] ?? json['scored_by']),
      mediaType: json['type'] as String?,
      status: json['status'] as String?,
      genres: [
        ..._jikanGenres(json['genres'] as List<dynamic>?),
        ..._jikanGenres(json['themes'] as List<dynamic>?),
        ..._jikanGenres((json['explicitGenres'] ?? json['explicit_genres']) as List<dynamic>?),
        ..._jikanGenres(json['demographics'] as List<dynamic>?),
      ],
      numEpisodes: jikanInt(json['episodes']),
      numVolumes: jikanInt(json['volumes']),
      numChapters: jikanInt(json['chapters']),
      startSeason: json['season'] != null
          ? Season(season: json['season'] as String, year: jikanInt(json['year']) ?? 0)
          : null,
      broadcast: broadcast != null
          ? Broadcast(
              dayOfTheWeek:
                  (broadcast['day'] as String?)?.toLowerCase() ?? '',
              startTime: broadcast['time'] as String? ?? '',
            )
          : null,
      source: json['source'] as String?,
      averageEpisodeDuration: _parseDuration(json['duration'] as String?),
      rating: json['rating'] as String?,
      studios: (json['studios'] as List<dynamic>?)
          ?.whereType<Map>()
          .map((s) => Studio(
                id: jikanInt(s['malId'] ?? s['mal_id']) ?? 0,
                name: s['name'] as String? ?? '',
              ))
          .toList(),
      serialization: serializations,
    );
  }

  static List<Genre> _jikanGenres(List<dynamic>? list) {
    if (list == null) return [];
    return list
        .whereType<Map>()
        .map((g) => Genre(
              id: jikanInt(g['malId'] ?? g['mal_id']) ?? 0,
              name: g['name'] as String? ?? '',
            ))
        .toList();
  }

  static int? _parseDuration(String? duration) {
    if (duration == null) return null;
    final digits = duration.replaceAll(RegExp(r'\D'), '');
    return int.tryParse(digits);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      if (mainPicture != null) 'main_picture': mainPicture!.toJson(),
      if (alternativeTitles != null)
        'alternative_titles': alternativeTitles!.toJson(),
      if (startDate != null) 'start_date': startDate,
      if (endDate != null) 'end_date': endDate,
      if (synopsis != null) 'synopsis': synopsis,
      if (mean != null) 'mean': mean,
      if (rank != null) 'rank': rank,
      if (popularity != null) 'popularity': popularity,
      if (numListUsers != null) 'num_list_users': numListUsers,
      if (numScoringUsers != null) 'num_scoring_users': numScoringUsers,
      if (nsfw != null) 'nsfw': nsfw,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (mediaType != null) 'media_type': mediaType,
      if (status != null) 'status': status,
      if (genres != null) 'genres': genres!.map((g) => g.toJson()).toList(),
      if (myListStatus != null) 'my_list_status': myListStatus!.toJson(),
      if (numEpisodes != null) 'num_episodes': numEpisodes,
      if (startSeason != null) 'start_season': startSeason!.toJson(),
      if (broadcast != null) 'broadcast': broadcast!.toJson(),
      if (source != null) 'source': source,
      if (averageEpisodeDuration != null)
        'average_episode_duration': averageEpisodeDuration,
      if (rating != null) 'rating': rating,
      if (pictures != null)
        'pictures': pictures!.map((p) => p.toJson()).toList(),
      if (background != null) 'background': background,
      if (relatedAnime != null)
        'related_anime': relatedAnime!.map((r) => r.toJson()).toList(),
      if (relatedManga != null)
        'related_manga': relatedManga!.map((r) => r.toJson()).toList(),
      if (recommendations != null)
        'recommendations': recommendations!.map((r) => r.toJson()).toList(),
      if (studios != null) 'studios': studios!.map((s) => s.toJson()).toList(),
      if (statistics != null) 'statistics': statistics!.toJson(),
      if (openingSongs != null)
        'opening_themes': openingSongs!.map((t) => t.toJson()).toList(),
      if (endingSongs != null)
        'ending_themes': endingSongs!.map((t) => t.toJson()).toList(),
      if (numVolumes != null) 'num_volumes': numVolumes,
      if (numChapters != null) 'num_chapters': numChapters,
      if (authors != null) 'authors': authors!.map((a) => a.toJson()).toList(),
      if (serialization != null)
        'serialization': serialization!.map((s) => s.toJson()).toList(),
    };
  }
}

class Picture {
  final String? medium;
  final String? large;

  Picture({this.medium, this.large});

  factory Picture.fromJson(Map<String, dynamic> json) {
    return Picture(
      medium: json['medium'] as String?,
      large: json['large'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (medium != null) 'medium': medium,
      if (large != null) 'large': large,
    };
  }
}

class AlternativeTitles {
  final List<String>? synonyms;
  final String? en;
  final String? ja;

  AlternativeTitles({this.synonyms, this.en, this.ja});

  factory AlternativeTitles.fromJson(Map<String, dynamic> json) {
    return AlternativeTitles(
      synonyms: (json['synonyms'] as List<dynamic>?)?.cast<String>(),
      en: json['en'] as String?,
      ja: json['ja'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (synonyms != null) 'synonyms': synonyms,
      if (en != null) 'en': en,
      if (ja != null) 'ja': ja,
    };
  }
}

class Genre {
  final int id;
  final String name;

  Genre({required this.id, required this.name});

  factory Genre.fromJson(Map<String, dynamic> json) {
    return Genre(
      id: json['id'] as int? ?? 0,
      name: json['name'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {'id': id, 'name': name};
  }
}

class MyListStatus {
  final String status;
  final int score;
  final int numEpisodesWatched;
  final bool isRewatching;
  final String updatedAt;

  /// Manga progress; null when MAL did not send it (anime, or a request
  /// that did not ask for `num_chapters_read` / `num_volumes_read`).
  final int? numChaptersRead;
  final int? numVolumesRead;
  final bool isRereading;

  /// Dates in MAL's own text form: `YYYY`, `YYYY-MM` or `YYYY-MM-DD`
  /// (a partial date stays partial). Null when unset.
  final String? startDate;
  final String? finishDate;
  final int priority;
  final String comments;
  final List<String> tags;
  final int numTimesRewatched;
  final int numTimesReread;
  final int rewatchValue;
  final int rereadValue;

  MyListStatus({
    required this.status,
    required this.score,
    required this.numEpisodesWatched,
    required this.isRewatching,
    required this.updatedAt,
    this.numChaptersRead,
    this.numVolumesRead,
    this.isRereading = false,
    this.startDate,
    this.finishDate,
    this.priority = 0,
    this.comments = '',
    this.tags = const [],
    this.numTimesRewatched = 0,
    this.numTimesReread = 0,
    this.rewatchValue = 0,
    this.rereadValue = 0,
  });

  static int? _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v');

  static String? _date(dynamic v) {
    final text = v?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  static List<String> _tags(dynamic v) {
    if (v is List) return [for (final t in v) t.toString()];
    if (v is String && v.isNotEmpty) {
      return v
          .split(',')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();
    }
    return const [];
  }

  factory MyListStatus.fromJson(Map<String, dynamic> json) {
    return MyListStatus(
      status: json['status'] ?? '',
      score: json['score'] ?? 0,
      numEpisodesWatched: json['num_episodes_watched'] ?? 0,
      isRewatching: json['is_rewatching'] ?? false,
      updatedAt: json['updated_at'] ?? '',
      numChaptersRead: _int(json['num_chapters_read']),
      numVolumesRead: _int(json['num_volumes_read']),
      isRereading: json['is_rereading'] ?? false,
      startDate: _date(json['start_date']),
      finishDate: _date(json['finish_date']),
      priority: _int(json['priority']) ?? 0,
      comments: json['comments']?.toString() ?? '',
      tags: _tags(json['tags']),
      numTimesRewatched: _int(json['num_times_rewatched']) ?? 0,
      numTimesReread: _int(json['num_times_reread']) ?? 0,
      rewatchValue: _int(json['rewatch_value']) ?? 0,
      rereadValue: _int(json['reread_value']) ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'status': status,
      'score': score,
      'num_episodes_watched': numEpisodesWatched,
      'is_rewatching': isRewatching,
      'updated_at': updatedAt,
      if (numChaptersRead != null) 'num_chapters_read': numChaptersRead,
      if (numVolumesRead != null) 'num_volumes_read': numVolumesRead,
      'is_rereading': isRereading,
      if (startDate != null) 'start_date': startDate,
      if (finishDate != null) 'finish_date': finishDate,
      'priority': priority,
      'comments': comments,
      'tags': tags,
      'num_times_rewatched': numTimesRewatched,
      'num_times_reread': numTimesReread,
      'rewatch_value': rewatchValue,
      'reread_value': rereadValue,
    };
  }
}

class Season {
  final String season;
  final int year;

  Season({required this.season, required this.year});

  factory Season.fromJson(Map<String, dynamic> json) {
    return Season(
      season: json['season'] ?? '',
      year: json['year'] ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {'season': season, 'year': year};
  }
}

class Broadcast {
  final String dayOfTheWeek;
  final String startTime;

  Broadcast({required this.dayOfTheWeek, required this.startTime});

  factory Broadcast.fromJson(Map<String, dynamic> json) {
    return Broadcast(
      dayOfTheWeek: json['day_of_the_week'] ?? '',
      startTime: json['start_time'] ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'day_of_the_week': dayOfTheWeek,
      'start_time': startTime,
    };
  }
}

class RelatedAnime {
  final Anime animenode;
  final String relationType;
  final String relationTypeFormatted;

  RelatedAnime({
    required this.animenode,
    required this.relationType,
    required this.relationTypeFormatted,
  });

  factory RelatedAnime.fromJson(Map<String, dynamic> json) {
    return RelatedAnime(
      animenode: Anime.fromMAlJson(json['node']),
      relationType: json['relation_type'] ?? '',
      relationTypeFormatted: json['relation_type_formatted'] ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'node': animenode.toJson(),
      'relation_type': relationType,
      'relation_type_formatted': relationTypeFormatted,
    };
  }
}

class RelatedManga {
  final Anime manganode;
  final String relationType;
  final String relationTypeFormatted;

  RelatedManga({
    required this.manganode,
    required this.relationType,
    required this.relationTypeFormatted,
  });

  factory RelatedManga.fromJson(Map<String, dynamic> json) {
    return RelatedManga(
      manganode: Anime.fromMAlJson(json['node']),
      relationType: json['relation_type'] ?? '',
      relationTypeFormatted: json['relation_type_formatted'] ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'node': manganode.toJson(),
      'relation_type': relationType,
      'relation_type_formatted': relationTypeFormatted,
    };
  }
}

class Recommendation {
  final Anime animenode;
  final int numRecommendations;

  Recommendation({
    required this.animenode,
    required this.numRecommendations,
  });

  factory Recommendation.fromJson(Map<String, dynamic> json) {
    return Recommendation(
      animenode: Anime.fromMAlJson(json['node']),
      numRecommendations: json['num_recommendations'] ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'node': animenode.toJson(),
      'num_recommendations': numRecommendations,
    };
  }
}

class Studio {
  final int id;
  final String name;

  Studio({required this.id, required this.name});

  factory Studio.fromJson(Map<String, dynamic> json) {
    return Studio(
      id: json['id'] as int? ?? 0,
      name: json['name'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {'id': id, 'name': name};
  }
}

class Statistics {
  final Status status;
  final int numListUsers;

  Statistics({
    required this.status,
    required this.numListUsers,
  });

  factory Statistics.fromJson(Map<String, dynamic> json) {
    return Statistics(
      status: Status.fromJson(json['status']),
      numListUsers: json['num_list_users'] ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'status': status.toJson(),
      'num_list_users': numListUsers,
    };
  }
}

class Status {
  final dynamic watching;
  final dynamic completed;
  final dynamic onHold;
  final dynamic dropped;
  final dynamic planToWatch;

  const Status({
    required this.watching,
    required this.completed,
    required this.onHold,
    required this.dropped,
    required this.planToWatch,
  });

  factory Status.fromJson(Map<String, dynamic> json) {
    return Status(
      watching: json['watching'],
      completed: json['completed'],
      onHold: json['on_hold'],
      dropped: json['dropped'],
      planToWatch: json['plan_to_watch'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'watching': watching,
      'completed': completed,
      'on_hold': onHold,
      'dropped': dropped,
      'plan_to_watch': planToWatch,
    };
  }
}

class ThemeSong {
  final int? id;
  final int? animeId;
  final String? name;

  ThemeSong({this.id, this.animeId, this.name});

  factory ThemeSong.fromJson(Map<String, dynamic>? json) {
    return json != null
        ? ThemeSong(
            id: json["id"], name: json["text"], animeId: json["anime_id"])
        : ThemeSong();
  }

  Map<String, dynamic> toJson() {
    return {"text": name, "id": id, "anime_id": animeId};
  }
}

class MalAuthorNode {
  final int id;
  final String firstName;
  final String lastName;

  MalAuthorNode(
      {required this.id, required this.firstName, required this.lastName});

  factory MalAuthorNode.fromJson(Map<String, dynamic> json) {
    return MalAuthorNode(
      id: json['id'] as int? ?? 0,
      firstName: json['first_name'] as String? ?? '',
      lastName: json['last_name'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'first_name': firstName,
        'last_name': lastName,
      };
}

class MalAuthor {
  final MalAuthorNode author;
  final String role;

  MalAuthor({required this.author, required this.role});

  factory MalAuthor.fromJson(Map<String, dynamic> json) {
    return MalAuthor(
      author:
          MalAuthorNode.fromJson(json['node'] as Map<String, dynamic>? ?? {}),
      role: json['role'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'node': author.toJson(),
        'role': role,
      };
}

class MalSerialization {
  final int id;
  final String name;

  MalSerialization({required this.id, required this.name});

  factory MalSerialization.fromJson(Map<String, dynamic> json) {
    final node = json['node'] as Map<String, dynamic>? ?? {};
    return MalSerialization(
      id: node['id'] as int? ?? 0,
      name: node['name'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'node': {'id': id, 'name': name},
      };
}

/// The data of an anime or manga card (list, search, ranking, season), read from MAL or
/// Jikan. A manga uses [numChapters] and [numVolumes] where an anime uses [numEpisodes].
class Anime {
  final int id;
  final String title;
  final String imageUrl;
  final double score;
  final int members;
  final int? rank;
  final int? popularity;
  final String? synopsis;
  final int? numEpisodes;
  final int? numVolumes;
  final String? startDate;
  final String? endDate;
  final String? mediaType;
  final String? status;
  final MyListStatus? myListStatus;
  final Broadcast? broadcast;
  final List<String>? genres;

  /// English, Japanese and other titles (MAL's `alternative_titles`, Jikan's
  /// `title_english` / `title_japanese` / `title_synonyms`); null when the source gave none.
  final AlternativeTitles? alternativeTitles;

  /// Manga: total chapters (`num_chapters`, Jikan `chapters`); null while unknown.
  final int? numChapters;

  /// Users who put the title in their favourites (Jikan `favorites`; MAL's API has no such
  /// field); null when unknown.
  final int? favorites;

  /// MAL's entry rating: `white` (safe), `gray` (may not be safe) or `black`
  /// (adult); null when the source did not say.
  final String? nsfw;

  /// Adult title (`black`).
  bool get isAdult => nsfw == 'black';

  /// Title shown with an "18+" mark (`black` or `gray`).
  bool get isNsfwRated => nsfw == 'black' || nsfw == 'gray';

  /// The title in [lang] (Settings > preferred title): the English or Japanese title when
  /// the source gave one, else MAL's main (romaji) title.
  String preferredTitle(TitleLang lang) {
    final alt = alternativeTitles;
    final picked = switch (lang) {
      TitleLang.en => alt?.en,
      TitleLang.ja => alt?.ja,
      TitleLang.ro => null,
    };
    return picked != null && picked.trim().isNotEmpty ? picked : title;
  }

  /// Total units of the title: chapters for a manga (episodes when a source put them there),
  /// episodes for an anime.
  int? totalUnits({required bool manga}) => manga ? (numChapters ?? numEpisodes) : numEpisodes;

  Anime({
    required this.id,
    required this.title,
    required this.imageUrl,
    required this.score,
    required this.members,
    this.rank,
    this.popularity,
    this.synopsis,
    this.numEpisodes,
    this.numVolumes,
    this.startDate,
    this.endDate,
    this.mediaType,
    this.status,
    this.myListStatus,
    this.broadcast,
    this.genres,
    this.nsfw,
    this.alternativeTitles,
    this.numChapters,
    this.favorites,
  });

  // Factory from Jikan (`jikan-edge` or Jikan v4 / Tenrai) API response
  factory Anime.fromJikanJson(Map<String, dynamic> json) {
    final aired = jikanMap(json['aired'] ?? json['published']);
    final broadcast = jikanMap(json['broadcast']);
    final broadcastDay = broadcast?['day'] as String?;
    return Anime(
      id: jikanInt(json['malId'] ?? json['mal_id']) ?? 0,
      title: (json['title'] as String?) ?? '',
      imageUrl: jikanBestImage(json, preferLarge: true) ?? '',
      score: jikanDouble(json['score']) ?? 0.0,
      members: jikanInt(json['members']) ?? 0,
      rank: jikanInt(json['rank']),
      popularity: jikanInt(json['popularity']),
      synopsis: json['synopsis'] as String?,
      numEpisodes: jikanInt(json['episodes']),
      numVolumes: jikanInt(json['volumes']),
      startDate: (aired?['from'] ?? json['startDate']) as String?,
      endDate: (aired?['to'] ?? json['endDate']) as String?,
      mediaType: json['type'] as String?, // Jikan uses 'type' for mediaType
      status: json['status'] as String?,
      broadcast: broadcastDay != null
          ? Broadcast(
              dayOfTheWeek: broadcastDay.toLowerCase(),
              startTime: broadcast?['time'] as String? ?? '',
            )
          : null,
      genres: [
        ...(json['genres'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((g) => g['name'] as String? ?? '')
            .where((n) => n.isNotEmpty),
        ...(json['themes'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((g) => g['name'] as String? ?? '')
            .where((n) => n.isNotEmpty),
      ],
      nsfw: nsfwFromJikanRating(json['rating'] as String?),
      alternativeTitles: _jikanAltTitles(json),
      numChapters: jikanInt(json['chapters']),
      favorites: jikanInt(json['favorites']),
    );
  }

  /// Jikan's English / Japanese titles: `title_english` / `title_japanese` (v4 and Tenrai),
  /// else the typed `titles` list.
  static AlternativeTitles? _jikanAltTitles(Map<String, dynamic> json) {
    String? text(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
    String? typed(String type) {
      final titles = json['titles'];
      if (titles is! List) return null;
      for (final t in titles) {
        if (t is Map && t['type'] == type) {
          final v = text(t['title']);
          if (v != null) return v;
        }
      }
      return null;
    }

    final en = text(json['title_english'] ?? json['titleEnglish']) ?? typed('English');
    final ja = text(json['title_japanese'] ?? json['titleJapanese']) ?? typed('Japanese');
    final synonyms = json['title_synonyms'] ?? json['titleSynonyms'];
    final syn = synonyms is List ? synonyms.whereType<String>().toList() : null;
    if (en == null && ja == null && (syn == null || syn.isEmpty)) return null;
    return AlternativeTitles(en: en, ja: ja, synonyms: syn);
  }

  /// MAL's `nsfw` value for a Jikan `rating` ("Rx - Hentai" is adult,
  /// "R+ - Mild Nudity" may not be safe); null when Jikan gives none.
  static String? nsfwFromJikanRating(String? rating) {
    if (rating == null || rating.isEmpty) return null;
    final code = rating.split(' ').first.toLowerCase();
    if (code == 'rx') return 'black';
    if (code == 'r+') return 'gray';
    return 'white';
  }

  // Factory from MAL API response
  factory Anime.fromMAlJson(Map<String, dynamic> json) {
    final mainPicture = json['main_picture'] as Map<String, dynamic>?;
    return Anime(
      id: json['id'] as int,
      title: json['title'] as String,
      imageUrl: mainPicture?['large'] as String? ??
          mainPicture?['medium'] as String? ??
          '',
      score: (json['mean'] ?? 0.0).toDouble(),
      members: (json['num_list_users'] ?? 0).toInt(),
      rank: json['rank'] as int?,
      popularity: json['popularity'] as int?,
      synopsis: json['synopsis'] as String?,
      numEpisodes: json['num_episodes'] as int?,
      numVolumes: json['num_volumes'] as int?,
      startDate: json['start_date'] as String?,
      endDate: json['end_date'] as String?,
      mediaType: json['media_type'] as String?,
      status: json['status'] as String?,
      myListStatus: json['my_list_status'] != null
          ? MyListStatus.fromJson(json['my_list_status'])
          : null,
      broadcast: json['broadcast'] != null
          ? Broadcast.fromJson(json['broadcast'])
          : null,
      genres: (json['genres'] as List<dynamic>?)
          ?.map((g) => g['name'] as String)
          .toList(),
      nsfw: json['nsfw'] as String?,
      alternativeTitles: json['alternative_titles'] is Map
          ? AlternativeTitles.fromJson(Map<String, dynamic>.from(json['alternative_titles'] as Map))
          : null,
      numChapters: json['num_chapters'] as int?,
      favorites: json['num_favorites'] as int?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'main_picture': {'large': imageUrl, 'medium': imageUrl},
      'mean': score,
      'num_list_users': members,
      'rank': rank,
      'popularity': popularity,
      'synopsis': synopsis,
      'num_episodes': numEpisodes,
      if (numVolumes != null) 'num_volumes': numVolumes,
      'start_date': startDate,
      'end_date': endDate,
      'media_type': mediaType,
      'status': status,
      'my_list_status': myListStatus?.toJson(),
      if (broadcast != null) 'broadcast': broadcast!.toJson(),
      if (genres != null) 'genres': genres!.map((g) => {'name': g}).toList(),
      if (nsfw != null) 'nsfw': nsfw,
      if (alternativeTitles != null) 'alternative_titles': alternativeTitles!.toJson(),
      if (numChapters != null) 'num_chapters': numChapters,
      if (favorites != null) 'num_favorites': favorites,
    };
  }
}
