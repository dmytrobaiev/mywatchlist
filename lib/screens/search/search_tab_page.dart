import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/screens/search/general_search_screen.dart';
import 'package:mywatchlist/screens/search/search_filters.dart' show SearchCategory;
import 'package:mywatchlist/pages/Anilist/anilist_search_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_search_page.dart';

/// Root widget for the dedicated `Search` bottom-navigation tab, hosting the
/// active tracker's search experience (MAL, AniList or Kitsu) inside the home shell.
class SearchTabPage extends StatelessWidget {
  final AccountType tracker;

  const SearchTabPage({super.key, this.tracker = AccountType.myanimelist});

  @override
  Widget build(BuildContext context) {
    if (tracker == AccountType.anilist) {
      return const AnilistSearchPage();
    }
    if (tracker == AccountType.kitsu) {
      return const KitsuSearchPage();
    }
    return const GeneralSearchScreen(
      category: SearchCategory.anime,
      showBackButton: false,
    );
  }
}
