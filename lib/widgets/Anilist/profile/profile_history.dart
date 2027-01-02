import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_profile_service.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_colors.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_heatmap.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_activity_feed.dart';

/// History tab (MAL's History): the activity heatmap of the last weeks over the user's
/// activity feed (list updates, statuses, messages, with likes and replies). The feed scrolls
/// by itself, so the tab starts under the pinned header by a spacer as tall as the overlap
/// the header absorbs.
class AnilistHistorySection extends StatefulWidget {
  final AnilistProfile profile;
  final bool isSelf;
  final AnilistProfileService? service;

  /// Replaces the activity feed (tests).
  final Widget? feed;

  const AnilistHistorySection({
    super.key,
    required this.profile,
    required this.isSelf,
    this.service,
    this.feed,
  });

  @override
  State<AnilistHistorySection> createState() => _AnilistHistorySectionState();
}

class _AnilistHistorySectionState extends State<AnilistHistorySection>
    with AutomaticKeepAliveClientMixin {
  List<AnilistActivityDay>? _days;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final id = widget.profile.data.id;
    if (id <= 0) return;
    // Decoration: a failure leaves the heatmap out, nothing to retry.
    (widget.service ?? AnilistProfileService.instance).loadActivityHistory(id).then((d) {
      if (mounted) setState(() => _days = d);
    }).catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final profile = widget.profile;
    if (profile.data.id <= 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final handle = NestedScrollView.sliverOverlapAbsorberHandleFor(context);
    final days = _days;
    final accent = anilistReadableAccent(anilistProfileColor(profile.profileColor) ?? cs.primary, cs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: handle,
          builder: (context, _) => SizedBox(height: handle.layoutExtent ?? 0),
        ),
        if (days != null && days.isNotEmpty)
          Card(
            margin: const EdgeInsets.fromLTRB(12, 10, 12, 2),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    S.of(context).Alpp_Heatmap_Summary(days.fold<int>(0, (a, d) => a + d.amount)),
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 10),
                  AnilistHeatmap(days: days, color: accent),
                ],
              ),
            ),
          ),
        Expanded(
          child: widget.feed ??
              AnilistActivityFeed(userId: profile.data.id, showComposer: widget.isSelf),
        ),
      ],
    );
  }
}
