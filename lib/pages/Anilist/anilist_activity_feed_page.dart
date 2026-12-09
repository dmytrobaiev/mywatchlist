import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_activity_feed.dart';

/// Standalone page hosting AniList's social activity feed (Following / Global)
/// reachable from the AniList Home "Following" section and Profile.
class AnilistActivityFeedPage extends StatelessWidget {
  const AnilistActivityFeedPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.of(context).Als_Activity)),
      body: const AnilistActivityFeed(),
    );
  }
}
