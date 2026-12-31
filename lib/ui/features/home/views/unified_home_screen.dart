import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/ui/features/home/views/mal/mal_home_page.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/homeappbar.dart';

/// True Catalogue.moe-style single canonical Home screen inside [UnifiedAppShell].
///
/// Every user sees the **exact same Home UI** regardless of which connected
/// tracker is chosen as Main List (`MyAnimeList`, `AniList`, `Kitsu`, `Simkl`):
/// canonical seasonal/ranking/news/airing sections paired with `HomeUserListSection`
/// reading directly from the active Main List tracker.
class UnifiedHomeScreen extends StatelessWidget {
  const UnifiedHomeScreen({
    super.key,
    required this.tracker,
    this.bodyOverride,
  });

  /// Active Main List tracker (used for telemetry / test overrides; never forks
  /// the Home UI into separate tracker apps).
  final AccountType tracker;

  /// Optional test hook replacing the network-backed Home body.
  final Widget Function(BuildContext context, AccountType tracker)? bodyOverride;

  @override
  Widget build(BuildContext context) {
    if (bodyOverride != null) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          children: [
            const AppBarHome(transparent: true, showSettings: true),
            Expanded(child: bodyOverride!(context, tracker)),
          ],
        ),
      );
    }
    return const MalHomePage();
  }
}
