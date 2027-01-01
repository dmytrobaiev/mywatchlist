import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_catalog.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_view.dart';

/// AniList's search and browse screen, both on MyAnimeList's search screen
/// ([AnilistSearchView]):
///
/// - A "view all" page of a home or explore row ([searchable] false): the titles of [query]
///   under [title], loaded at opening, with the filters, the order and the search field.
/// - AniList's own search ([searchable]): the field, the kinds Anime · Manga · Characters ·
///   Staff · Studios · Users, the filter sheet (every `Page.media` filter and the order) and
///   removable chips of the active filters; before a search the history and browse rows.
class AnilistBrowseScreen extends StatelessWidget {
  final String title;
  final AnilistMediaQuery query;
  final bool searchable;
  final AnilistDiscoverService? service;
  final AnilistCatalog? catalog;

  /// The kind the search opens on; titles of [query]'s category by default.
  final AnilistSearchKind? kind;

  /// A searchable screen that shows every result of [kind] at once (a "view all").
  final bool browse;

  const AnilistBrowseScreen({
    super.key,
    required this.title,
    required this.query,
    this.searchable = false,
    this.service,
    this.catalog,
    this.kind,
    this.browse = false,
  });

  @override
  Widget build(BuildContext context) => AnilistSearchView(
        kind: kind,
        query: query,
        title: title.isEmpty ? null : title,
        browse: browse || !searchable,
        service: service,
        catalog: catalog,
      );
}
