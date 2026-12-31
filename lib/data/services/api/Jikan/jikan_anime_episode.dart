import 'package:mywatchlist/data/services/api/Jikan/jikan_json.dart';

class AnimeEpisode {
  final int? malId;
  final String? url;
  final String? title;
  final String? titleJapanese;
  final String? titleRomanji;
  final int? duration;
  final String? aired;
  final double? score;
  final int? replies;
  final String? synopsis;
  final bool? filler;
  final bool? recap;
  final String? forumUrl;
  final String? imageUrl;

  AnimeEpisode({
    this.malId,
    this.url,
    this.title,
    this.titleJapanese,
    this.titleRomanji,
    this.duration,
    this.aired,
    this.score,
    this.replies,
    this.synopsis,
    this.filler,
    this.recap,
    this.forumUrl,
    this.imageUrl,
  });

  factory AnimeEpisode.fromJson(Map<String, dynamic> json) {
    final images = json['images'];
    final jpg = images is Map ? images['jpg'] : null;
    final rawImage = jpg is Map
        ? (jpg['image_url'] ?? jpg['large_image_url'])
        : json['imageUrl'];
    return AnimeEpisode(
      malId: jikanInt(json['malId'] ?? json['mal_id'] ?? json['number']),
      url: json['url'] as String?,
      title: json['title'] as String?,
      titleJapanese: (json['titleJapanese'] ?? json['title_japanese']) as String?,
      titleRomanji: (json['titleRomanji'] ?? json['title_romanji']) as String?,
      duration: jikanInt(json['duration']),
      aired: json['aired'] as String?,
      score: jikanDouble(json['score']),
      replies: jikanInt(json['forumReplies'] ?? json['replies']),
      synopsis: jikanStr(json['synopsis']),
      filler: json['filler'] as bool?,
      recap: json['recap'] as bool?,
      forumUrl: (json['forumUrl'] ?? json['forum_url']) as String?,
      imageUrl: rawImage is String && rawImage.trim().isNotEmpty ? rawImage.trim() : null,
    );
  }
}

class Pagination {
  final int? lastVisiblePage;
  final bool? hasNextPage;

  Pagination({
    this.lastVisiblePage,
    this.hasNextPage,
  });

  factory Pagination.fromJson(Map<String, dynamic>? json) {
    if (json == null) return Pagination(hasNextPage: false);
    return Pagination(
      lastVisiblePage: jikanLastVisiblePage(json),
      hasNextPage: jikanHasNextPage(json),
    );
  }
}

class AnimeEpisodesResponse {
  final List<AnimeEpisode> data;
  final Pagination pagination;

  AnimeEpisodesResponse({
    required this.data,
    required this.pagination,
  });

  factory AnimeEpisodesResponse.fromJson(Map<String, dynamic> json) {
    return AnimeEpisodesResponse(
      data: ((json['data'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => AnimeEpisode.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      pagination: Pagination.fromJson(jikanPagination(json)),
    );
  }
}
