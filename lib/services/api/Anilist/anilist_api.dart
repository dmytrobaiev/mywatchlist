import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';

/// The AniList title search of the tracker sync (public data, no session). It goes through
/// [AnilistGraphql] so it takes a token of the shared rate limiter and maps errors to
/// [AnilistError]. Scores are asked as `weightedScore` (0-100; `averageScore` is deprecated):
/// read them with [AnilistMedia.scoreOf].
class AnilistApi {
  /// Runs the public [query] and answers `{'data': …}` (the shape the callers read).
  static Future<Map<String, dynamic>> _graphqlQuery(
    String query, {
    Map<String, dynamic>? variables,
  }) async {
    final data = await AnilistGraphql.instance.query(query, variables: variables ?? const {});
    return {'data': data};
  }

  /// Search for media (anime/manga) with various filters.
  static Future<Map<String, dynamic>> searchMedia({
    String? type,
    String? search,
    int? page,
    int? perPage,
    String? sort,
    String? season,
    int? seasonYear,
    List<String>? genres,
  }) async {
    const query = '''
    query (
      \$type: MediaType,
      \$search: String,
      \$page: Int,
      \$perPage: Int,
      \$sort: [MediaSort],
      \$season: MediaSeason,
      \$seasonYear: Int,
      \$genres: [String]
    ) {
      Page(page: \$page, perPage: \$perPage) {
        pageInfo {
          total
          currentPage
          lastPage
          hasNextPage
          perPage
        }
        media(
          type: \$type,
          search: \$search,
          sort: \$sort,
          season: \$season,
          seasonYear: \$seasonYear,
          genre_in: \$genres
        ) {
          id
          title {
            romaji
            english
            native
          }
          coverImage {
            large
            medium
          }
          bannerImage
          format
          status
          episodes
          chapters
          volumes
          weightedScore
          popularity
          description
          startDate {
            year
            month
            day
          }
          endDate {
            year
            month
            day
          }
          genres
          tags {
            name
          }
        }
      }
    }
    ''';

    final variables = <String, dynamic>{
      if (type != null) 'type': type,
      if (search != null) 'search': search,
      if (page != null) 'page': page,
      if (perPage != null) 'perPage': perPage,
      if (sort != null) 'sort': [sort],
      if (season != null) 'season': season,
      if (seasonYear != null) 'seasonYear': seasonYear,
      if (genres != null) 'genres': genres,
    };

    return _graphqlQuery(query, variables: variables);
  }
}
