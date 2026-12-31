import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/models/media_detail_snapshot.dart';

/// Pure Domain Use Case implementing Catalogue-style multi-source detail
/// composition: the Main Tracker's [primary] snapshot always wins on core
/// identity and populated primary fields, while [enrichments] from linked
/// secondary trackers deterministically fill missing banners, trailers,
/// tags, genres, airing timestamps, and cross-tracker score comparisons.
class MergeMediaDetail {
  const MergeMediaDetail();

  MediaDetailSnapshot call({
    required MediaDetailSnapshot primary,
    List<MediaDetailSnapshot> enrichments = const <MediaDetailSnapshot>[],
  }) {
    final sources = <AccountType>{
      if (primary.source != AccountType.none) primary.source,
      ...primary.contributingSources,
    };
    final scores = <AccountType, double>{
      ...primary.scoresBySource,
      if (primary.source != AccountType.none &&
          primary.meanScore != null &&
          primary.meanScore! > 0)
        primary.source: primary.meanScore!,
    };

    String? pickStr(String? current, String? candidate) {
      if (current != null && current.trim().isNotEmpty) return current;
      if (candidate != null && candidate.trim().isNotEmpty) return candidate;
      return current;
    }

    int? pickPositiveInt(int? current, int? candidate) {
      if (current != null && current > 0) return current;
      if (candidate != null && candidate > 0) return candidate;
      return current;
    }

    List<String> mergeStrings(List<String> base, List<String> extra) {
      final seen = <String>{for (final s in base) s.trim().toLowerCase()};
      final out = <String>[...base];
      for (final raw in extra) {
        final trimmed = raw.trim();
        if (trimmed.isEmpty) continue;
        if (seen.add(trimmed.toLowerCase())) {
          out.add(trimmed);
        }
      }
      return out;
    }

    var englishTitle = primary.englishTitle;
    var nativeTitle = primary.nativeTitle;
    var synopsis = primary.synopsis;
    var posterUrl = primary.posterUrl;
    var bannerUrl = primary.bannerUrl;
    var meanScore = primary.meanScore;
    var rank = primary.rank;
    var popularity = primary.popularity;
    var members = primary.members;
    var totalUnits = primary.totalUnits;
    var totalVolumes = primary.totalVolumes;
    var status = primary.status;
    var mediaType = primary.mediaType;
    var genres = List<String>.of(primary.genres);
    var tags = List<String>.of(primary.tags);
    var trailerUrl = primary.trailerUrl;
    var nextAiringAt = primary.nextAiringAt;
    var nextAiringEpisode = primary.nextAiringEpisode;

    for (final extra in enrichments) {
      if (extra.source != AccountType.none) {
        sources.add(extra.source);
        if (extra.meanScore != null && extra.meanScore! > 0) {
          scores.putIfAbsent(extra.source, () => extra.meanScore!);
        }
      }
      sources.addAll(extra.contributingSources);
      for (final entry in extra.scoresBySource.entries) {
        scores.putIfAbsent(entry.key, () => entry.value);
      }

      englishTitle = pickStr(englishTitle, extra.englishTitle);
      nativeTitle = pickStr(nativeTitle, extra.nativeTitle);
      synopsis = pickStr(synopsis, extra.synopsis);
      posterUrl = pickStr(posterUrl, extra.posterUrl);
      bannerUrl = pickStr(bannerUrl, extra.bannerUrl);
      if ((meanScore == null || meanScore <= 0) &&
          extra.meanScore != null &&
          extra.meanScore! > 0) {
        meanScore = extra.meanScore;
      }
      rank = pickPositiveInt(rank, extra.rank);
      popularity = pickPositiveInt(popularity, extra.popularity);
      members = pickPositiveInt(members, extra.members);
      totalUnits = pickPositiveInt(totalUnits, extra.totalUnits);
      totalVolumes = pickPositiveInt(totalVolumes, extra.totalVolumes);
      status = pickStr(status, extra.status);
      mediaType = pickStr(mediaType, extra.mediaType);
      genres = mergeStrings(genres, extra.genres);
      tags = mergeStrings(tags, extra.tags);
      trailerUrl = pickStr(trailerUrl, extra.trailerUrl);
      if (nextAiringAt == null && extra.nextAiringAt != null) {
        nextAiringAt = extra.nextAiringAt;
        nextAiringEpisode ??= extra.nextAiringEpisode;
      }
    }

    return MediaDetailSnapshot(
      source: primary.source,
      kind: primary.kind,
      siteId: primary.siteId,
      title: primary.title,
      englishTitle: englishTitle,
      nativeTitle: nativeTitle,
      synopsis: synopsis,
      posterUrl: posterUrl,
      bannerUrl: bannerUrl,
      meanScore: meanScore,
      rank: rank,
      popularity: popularity,
      members: members,
      totalUnits: totalUnits,
      totalVolumes: totalVolumes,
      status: status,
      mediaType: mediaType,
      genres: List<String>.unmodifiable(genres),
      tags: List<String>.unmodifiable(tags),
      trailerUrl: trailerUrl,
      nextAiringAt: nextAiringAt,
      nextAiringEpisode: nextAiringEpisode,
      scoresBySource: Map<AccountType, double>.unmodifiable(scores),
      contributingSources: Set<AccountType>.unmodifiable(sources),
    );
  }
}
