import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/header/next_episode.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_videos.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/anime_detailed_html.dart';
import 'package:mywatchlist/data/services/api/meta/meta_api.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/media_platforms.dart';

/// Load state of the main MyAnimeList details (the scraped page and the
/// videos are optional extras and never block the screen).
enum DetailLoadState { loading, loaded, failed }

/// Immutable snapshot of everything the detail screen knows about one
/// anime/manga. The screen replaces it with [copyWith] each time a source
/// answers; the parsed lists below are computed once per snapshot, not on
/// every build.
@immutable
class DetailData {
  final int id;

  /// `anime` or `manga`.
  final String category;

  /// The card the user tapped (title and cover shown while loading).
  final Anime? node;
  final String? heroTag;

  /// MyAnimeList API details; null while loading or after a failure.
  final MalAnime? content;

  /// Scraped MAL page (`MwlApi.getAnimeDetailedHtml`): adaptations,
  /// characters, staff, interest stacks, links.
  final Map<String, dynamic>? html;

  /// Jikan videos (anime only).
  final AnimeVideos? videos;

  /// Related links of the airing schedule (`ScheduleLinks.forMalId`).
  final RelatedLinks? scheduleLinks;

  /// Next episode of an airing anime (LiveChart), for the header countdown.
  final NextEpisode? nextEpisode;

  /// Logos and banner from the metadata API (anime only); null until it answers.
  final MetaArt? art;

  /// True while an anime's metadata art fetch is still in flight, so the header
  /// waits before falling back to [coverUrl] as the backdrop.
  final bool artPending;

  /// Openings and endings from AnimeThemes (anime only); null until they come.
  final List<MetaTheme>? themes;

  final DetailLoadState state;

  /// Error of the last failed MyAnimeList load.
  final Object? error;

  DetailData({
    required this.id,
    required this.category,
    this.node,
    this.heroTag,
    this.content,
    this.html,
    this.videos,
    this.scheduleLinks,
    this.nextEpisode,
    this.art,
    this.artPending = false,
    this.themes,
    this.state = DetailLoadState.loading,
    this.error,
  });

  DetailData copyWith({
    MalAnime? content,
    Map<String, dynamic>? html,
    AnimeVideos? videos,
    RelatedLinks? scheduleLinks,
    NextEpisode? nextEpisode,
    MetaArt? art,
    bool? artPending,
    List<MetaTheme>? themes,
    DetailLoadState? state,
    Object? error,
  }) {
    return DetailData(
      id: id,
      category: category,
      node: node,
      heroTag: heroTag,
      content: content ?? this.content,
      html: html ?? this.html,
      videos: videos ?? this.videos,
      scheduleLinks: scheduleLinks ?? this.scheduleLinks,
      nextEpisode: nextEpisode ?? this.nextEpisode,
      art: art ?? this.art,
      artPending: artPending ?? this.artPending,
      themes: themes ?? this.themes,
      state: state ?? this.state,
      error: error,
    );
  }

  bool get isManga => category == 'manga';
  bool get isAnime => !isManga;
  bool get hasContent => content != null;

  /// Title used by section links (forum, featured articles).
  String get title => content?.title ?? node?.title ?? '';

  /// Cover of the tapped card first (it is already in the image cache),
  /// then the API cover.
  String get coverUrl {
    final nodeUrl = node?.imageUrl;
    if (nodeUrl != null && nodeUrl.isNotEmpty) return nodeUrl;
    return content?.mainPicture?.large ?? '';
  }

  /// Cover then every API picture, for the zoomable gallery.
  late final List<String> galleryUrls = [
    coverUrl,
    ...?content?.pictures?.map((e) => e.large).whereType<String>(),
  ];

  late final List<AdaptNode> adaptations =
      _parseList(html?['adaptation'], AdaptNode.fromJson);

  late final List<CharactersVoiceActors> charactersVoiceActors =
      _parseList(html?['charactersVoiceActors'], CharactersVoiceActors.fromJson);

  late final List<MangaCharacters> mangaCharacters =
      _parseList(html?['mangaCharacters'], MangaCharacters.fromJson);

  late final List<CharacterNode> staff =
      _parseList(html?['staff'], CharacterNode.fromJson);

  late final List<InterestStack> interestStacks =
      _parseList(html?['interestStacks'], InterestStack.fromJson);

  /// Streaming, "available at" and resource links of the scraped page.
  late final List<AnimeLink> links = _parseLinks();

  bool get isStreamingBlank {
    final htmlBlank = html == null ||
        (nullOrEmpty(html!['availableAt']) &&
            nullOrEmpty(html!['resources']) &&
            nullOrEmpty(html!['streamingPlatforms']));
    return htmlBlank && (scheduleLinks?.isEmpty ?? true);
  }

  static List<T> _parseList<T>(
      dynamic raw, T Function(Map<String, dynamic>) fromJson) {
    if (raw is! List) return const [];
    final result = <T>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) result.add(fromJson(item));
    }
    return result;
  }

  List<AnimeLink> _parseLinks() {
    final source = html;
    if (source == null) return const [];
    final links = <AnimeLink>[];
    void add(dynamic list, LinkType type) {
      if (list is! List) return;
      for (final item in list) {
        if (item is! Map) continue;
        final name = item['name']?.toString();
        final url = item['url']?.toString();
        if (name == null || url == null || name.isEmpty || url.isEmpty) {
          continue;
        }
        links.add(AnimeLink(
          name: name,
          url: url,
          imageUrl: item['imageUrl']?.toString(),
          linkType: type,
        ));
      }
    }

    add(source['availableAt'], LinkType.availableAt);
    add(source['resources'], LinkType.resources);
    add(source['streamingPlatforms'], LinkType.streaming);
    return links;
  }
}
