import 'package:mywatchlist/services/api/Jikan/jikan_common.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart';

export 'package:mywatchlist/services/api/Jikan/jikan_common.dart' show Pagination, User, Images, ImageFormat;

class AnimeUserUpdate {
  final User? user;
  final int? score;
  final String? status;
  final int? episodesSeen;
  final int? episodesTotal;
  final int? volumesRead;
  final int? volumesTotal;
  final int? chaptersRead;
  final int? chaptersTotal;
  final String? date;

  AnimeUserUpdate({
    this.user,
    this.score,
    this.status,
    this.episodesSeen,
    this.episodesTotal,
    this.volumesRead,
    this.volumesTotal,
    this.chaptersRead,
    this.chaptersTotal,
    this.date,
  });

  factory AnimeUserUpdate.fromJson(Map<String, dynamic> json) {
    final user = User.fromEntry(json);

    final progress = jikanInt(json['progress']);
    final total = jikanInt(json['total']);

    return AnimeUserUpdate(
      user: user,
      score: jikanInt(json['score']),
      status: json['status'] as String?,
      episodesSeen: jikanInt(json['episodesSeen'] ?? json['episodes_seen']) ?? progress,
      episodesTotal: jikanInt(json['episodesTotal'] ?? json['episodes_total']) ?? total,
      volumesRead: jikanInt(json['volumesRead'] ?? json['volumes_read']),
      volumesTotal: jikanInt(json['volumesTotal'] ?? json['volumes_total']),
      chaptersRead: jikanInt(json['chaptersRead'] ?? json['chapters_read']) ?? progress,
      chaptersTotal: jikanInt(json['chaptersTotal'] ?? json['chapters_total']) ?? total,
      date: json['date'] as String?,
    );
  }
}

class AnimeUserUpdatesResponse {
  final List<AnimeUserUpdate> data;
  final Pagination pagination;

  AnimeUserUpdatesResponse({
    required this.data,
    required this.pagination,
  });

  factory AnimeUserUpdatesResponse.fromJson(Map<String, dynamic> json) {
    return AnimeUserUpdatesResponse(
      data: ((json['data'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => AnimeUserUpdate.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      pagination: Pagination.fromJson(jikanPagination(json)),
    );
  }
}
