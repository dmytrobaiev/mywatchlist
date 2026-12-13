import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/screens/search/general_search_screen.dart';
import 'package:mywatchlist/screens/search/search_filters.dart' show SearchCategory;
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart'
    show AnilistMediaQuery;
import 'package:mywatchlist/widgets/Anilist/anilist_browse_screen.dart';

/// Root widget for the dedicated `Search` bottom-navigation tab, hosting the
/// active tracker's search experience (MAL or AniList) inside the home shell.
class SearchTabPage extends StatelessWidget {
  final AccountType tracker;

  const SearchTabPage({super.key, this.tracker = AccountType.myanimelist});

  @override
  Widget build(BuildContext context) {
    if (tracker == AccountType.anilist) {
      return const AnilistBrowseScreen(
        title: '',
        query: AnilistMediaQuery(category: 'anime', sort: 'SEARCH_MATCH'),
        searchable: true,
        autoFocus: false,
      );
    }
    return const GeneralSearchScreen(
      category: SearchCategory.anime,
      showBackButton: false,
    );
  }
}
