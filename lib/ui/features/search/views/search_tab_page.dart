import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/ui/features/search/views/unified_search_screen.dart';

/// Root widget for the dedicated `Search` bottom-navigation tab; delegates to
/// [UnifiedSearchScreen] across all four Main Trackers.
class SearchTabPage extends StatelessWidget {
  final AccountType tracker;

  const SearchTabPage({super.key, this.tracker = AccountType.myanimelist});

  @override
  Widget build(BuildContext context) => UnifiedSearchScreen(tracker: tracker);
}
