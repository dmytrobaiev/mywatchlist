import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_view.dart';

/// The Search tab of the AniList app: MyAnimeList's search screen over AniList (kinds,
/// autocomplete, history, filters, browse rows), [AnilistSearchView]. As a tab it has no back
/// button; pushed, it gets one.
class AnilistSearchPage extends StatelessWidget {
  const AnilistSearchPage({super.key});

  @override
  Widget build(BuildContext context) => const AnilistSearchView();
}
