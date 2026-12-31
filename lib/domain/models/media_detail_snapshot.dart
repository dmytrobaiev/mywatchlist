import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/identity/work_identity.dart';

/// Canonical, tracker-agnostic media detail snapshot used by
/// `MediaDetailRepository` and `MergeMediaDetail` to compose data from a Main
/// Tracker plus secondary enriching sources (Catalogue's multi-source pattern).
@immutable
class MediaDetailSnapshot {
  const MediaDetailSnapshot({
    required this.source,
    required this.kind,
    required this.siteId,
    required this.title,
    this.englishTitle,
    this.nativeTitle,
    this.synopsis,
    this.posterUrl,
    this.bannerUrl,
    this.meanScore,
    this.rank,
    this.popularity,
    this.members,
    this.totalUnits,
    this.totalVolumes,
    this.status,
    this.mediaType,
    this.genres = const <String>[],
    this.tags = const <String>[],
    this.trailerUrl,
    this.nextAiringAt,
    this.nextAiringEpisode,
    this.scoresBySource = const <AccountType, double>{},
    this.contributingSources = const <AccountType>{},
  });

  final AccountType source;
  final MediaKind kind;
  final String siteId;
  final String title;
  final String? englishTitle;
  final String? nativeTitle;
  final String? synopsis;
  final String? posterUrl;
  final String? bannerUrl;

  /// Normalized 0..10 community mean score.
  final double? meanScore;
  final int? rank;
  final int? popularity;
  final int? members;
  final int? totalUnits;
  final int? totalVolumes;
  final String? status;
  final String? mediaType;
  final List<String> genres;
  final List<String> tags;
  final String? trailerUrl;
  final DateTime? nextAiringAt;
  final int? nextAiringEpisode;
  final Map<AccountType, double> scoresBySource;
  final Set<AccountType> contributingSources;

  Map<String, Object?> toJson() => <String, Object?>{
        'source': source.name,
        'kind': kind.name,
        'siteId': siteId,
        'title': title,
        'englishTitle': englishTitle,
        'nativeTitle': nativeTitle,
        'synopsis': synopsis,
        'posterUrl': posterUrl,
        'bannerUrl': bannerUrl,
        'meanScore': meanScore,
        'rank': rank,
        'popularity': popularity,
        'members': members,
        'totalUnits': totalUnits,
        'totalVolumes': totalVolumes,
        'status': status,
        'mediaType': mediaType,
        'genres': genres,
        'tags': tags,
        'trailerUrl': trailerUrl,
        'nextAiringAt': nextAiringAt?.toUtc().toIso8601String(),
        'nextAiringEpisode': nextAiringEpisode,
        'scoresBySource': <String, double>{
          for (final e in scoresBySource.entries) e.key.name: e.value,
        },
        'contributingSources': <String>[
          for (final s in contributingSources) s.name,
        ],
      };

  factory MediaDetailSnapshot.fromJson(Map<String, dynamic> json) {
    final source = accountTypeFromName('${json['source'] ?? ''}');
    final rawScores = json['scoresBySource'];
    final scores = <AccountType, double>{};
    if (rawScores is Map) {
      for (final entry in rawScores.entries) {
        final t = accountTypeFromName('${entry.key}');
        final v = entry.value;
        if (t != AccountType.none && v is num) {
          scores[t] = v.toDouble();
        }
      }
    }
    final rawSources = json['contributingSources'];
    final sources = <AccountType>{};
    if (rawSources is List) {
      for (final item in rawSources) {
        final t = accountTypeFromName('$item');
        if (t != AccountType.none) sources.add(t);
      }
    }
    return MediaDetailSnapshot(
      source: source,
      kind: MediaKind.fromCategory('${json['kind'] ?? 'anime'}'),
      siteId: '${json['siteId'] ?? ''}',
      title: '${json['title'] ?? ''}',
      englishTitle: json['englishTitle'] as String?,
      nativeTitle: json['nativeTitle'] as String?,
      synopsis: json['synopsis'] as String?,
      posterUrl: json['posterUrl'] as String?,
      bannerUrl: json['bannerUrl'] as String?,
      meanScore: (json['meanScore'] as num?)?.toDouble(),
      rank: (json['rank'] as num?)?.toInt(),
      popularity: (json['popularity'] as num?)?.toInt(),
      members: (json['members'] as num?)?.toInt(),
      totalUnits: (json['totalUnits'] as num?)?.toInt(),
      totalVolumes: (json['totalVolumes'] as num?)?.toInt(),
      status: json['status'] as String?,
      mediaType: json['mediaType'] as String?,
      genres: (json['genres'] as List?)?.whereType<String>().toList() ?? const <String>[],
      tags: (json['tags'] as List?)?.whereType<String>().toList() ?? const <String>[],
      trailerUrl: json['trailerUrl'] as String?,
      nextAiringAt: json['nextAiringAt'] is String
          ? DateTime.tryParse(json['nextAiringAt'] as String)
          : null,
      nextAiringEpisode: (json['nextAiringEpisode'] as num?)?.toInt(),
      scoresBySource: scores,
      contributingSources: sources,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MediaDetailSnapshot &&
      other.source == source &&
      other.kind == kind &&
      other.siteId == siteId &&
      other.title == title &&
      other.englishTitle == englishTitle &&
      other.nativeTitle == nativeTitle &&
      other.synopsis == synopsis &&
      other.posterUrl == posterUrl &&
      other.bannerUrl == bannerUrl &&
      other.meanScore == meanScore &&
      other.rank == rank &&
      other.popularity == popularity &&
      other.members == members &&
      other.totalUnits == totalUnits &&
      other.totalVolumes == totalVolumes &&
      other.status == status &&
      other.mediaType == mediaType &&
      listEquals(other.genres, genres) &&
      listEquals(other.tags, tags) &&
      other.trailerUrl == trailerUrl &&
      other.nextAiringAt == nextAiringAt &&
      other.nextAiringEpisode == nextAiringEpisode &&
      mapEquals(other.scoresBySource, scoresBySource) &&
      setEquals(other.contributingSources, contributingSources);

  @override
  int get hashCode => Object.hash(
        source,
        kind,
        siteId,
        title,
        englishTitle,
        nativeTitle,
        synopsis,
        posterUrl,
        bannerUrl,
        meanScore,
        rank,
        popularity,
        members,
        totalUnits,
        totalVolumes,
        status,
        mediaType,
        trailerUrl,
        nextAiringAt,
        nextAiringEpisode,
      );
}
