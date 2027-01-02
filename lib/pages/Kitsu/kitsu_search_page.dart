import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_view.dart';

/// The Search tab of the Kitsu app: MyAnimeList's search screen over Kitsu (kinds,
/// autocomplete, history, filters, season picker and ranking cards), [KitsuSearchView]. As a
/// tab it has no back button; pushed, it gets one.
class KitsuSearchPage extends StatelessWidget {
  const KitsuSearchPage({super.key});

  @override
  Widget build(BuildContext context) => const KitsuSearchView();
}
