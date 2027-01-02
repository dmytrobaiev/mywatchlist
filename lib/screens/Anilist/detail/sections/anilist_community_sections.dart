import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_host.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_widgets.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_thread_tile.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_format.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/pages/Anilist/anilist_activity_page.dart' show openAnilistActivity;
import 'package:mywatchlist/widgets/Anilist/social/anilist_links.dart' show openAnilistUser;
import 'package:mywatchlist/widgets/Anilist/social/anilist_review_tile.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart' show formatAnilistTime;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Reviews: AniList's most helpful reviews of the title (a tap opens the review in the app);
/// the arrow opens every review, with its sorts and "Write a review".
AnilistDetailSection? anilistReviewsSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null || d.reviews.isEmpty) return null;
  return AnilistDetailSection(
    AnilistSectionType.reviews,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final r in d.reviews.take(3)) AnilistReviewTile(review: r, showMedia: false)],
    ),
    onViewAll: (_) => host.openAllReviews(),
  );
}

/// Forums: the title's forum threads (stickies first, then by last reply), a tap opens the
/// thread in the app; the arrow every thread of the title.
AnilistDetailSection? anilistForumsSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null || d.threads.isEmpty) return null;
  return AnilistDetailSection(
    AnilistSectionType.forums,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final t in d.threads) AnilistThreadTile(thread: t)],
    ),
    onViewAll: (_) => host.openAllThreads(),
  );
}

/// Following (the MAL page's User updates): the entries of the users the viewer follows on
/// the title (status, progress, score in their own format), then the title's recent activity
/// on AniList, read when the section comes near the screen.
AnilistDetailSection? anilistFollowingSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null) return null;
  return AnilistDetailSection(
    AnilistSectionType.following,
    Builder(builder: (context) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final colors = AppColors.of(context);
      const inset = anilistDetailPadding + 10;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data.signedIn) ...[
            if (d.following.isEmpty)
              AnilistDetailMessage(S.current.Amp_No_Following)
            else
              for (final f in d.following.take(10))
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: inset),
                  leading: ClipOval(
                    child: AppImage(
                      url: f.user.avatarUrl,
                      width: 40,
                      height: 40,
                      placeholderColor: scheme.surfaceContainerHighest,
                    ),
                  ),
                  title: Text(f.user.name),
                  subtitle: f.status == null
                      ? null
                      : Text(
                          [
                            AnilistLabels.listStatus(f.status!, anime: d.isAnime),
                            if (f.progress > 0 && f.status != 'COMPLETED')
                              d.total > 0 ? '${f.progress} / ${d.total}' : '${f.progress}',
                          ].join(' · '),
                          style: TextStyle(color: colors.statusOf(f.status)?.color),
                        ),
                  trailing: AnilistUserScore(
                    raw: f.scoreRaw,
                    format: f.scoreFormat,
                    style: theme.textTheme.titleSmall?.copyWith(color: scheme.primary),
                  ),
                  onTap: () => openAnilistUser(context, f.user.name),
                ),
            const SizedBox(height: 12),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(inset, 0, anilistDetailPadding, 4),
            child: Row(children: [
              Expanded(child: Text(S.current.Amp_Recent_Activity, style: theme.textTheme.titleSmall)),
              TextButton(onPressed: host.openActivity, child: Text(S.current.Smp_View_All)),
            ]),
          ),
          AnilistLazyLoad<List<AnilistActivity>>(
            key: ValueKey(('anilist-activity', d.id, host.generation)),
            load: host.recentActivity,
            builder: (context, items, done) {
              if (!done) return const AnilistBlockSkeleton(height: 120);
              if (items == null || items.isEmpty) return AnilistDetailMessage(S.current.Alt_No_Activity);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final a in items.take(AnilistActivityRow.maxRows))
                    AnilistActivityRow(activity: a, now: host.now()),
                ],
              );
            },
          ),
        ],
      );
    }),
  );
}

/// One activity of the title in the look of the Following rows above it (MAL's User updates):
/// the round avatar (a tap opens the profile), the name, and one line with what was done in
/// its status colour ("Read chapters 32–37") and when. The title is the page's own: it is not
/// repeated. A tap opens the activity.
class AnilistActivityRow extends StatelessWidget {
  /// Rows shown on the page; "View all" opens the rest.
  static const int maxRows = 5;

  final AnilistActivity activity;
  final DateTime now;

  const AnilistActivityRow({super.key, required this.activity, required this.now});

  /// What the activity did, without the title ("Watched episodes 3–4"), and the list status
  /// whose colour it takes; null for a status post or a message.
  static (String, String?)? action(AnilistActivity a) {
    if (a.kind != AnilistActivityKind.list) return null;
    final s = S.current;
    final verb = (a.status ?? '').trim().toLowerCase();
    final p = (a.progress ?? '').trim().replaceAll(RegExp(r'\s*-\s*'), '\u2013');
    final many = p.contains('\u2013') ? 2 : 1;
    if (p.isNotEmpty) {
      switch (verb) {
        case 'watched episode':
          return (s.Alft_Activity_Watched(many, p), 'CURRENT');
        case 'rewatched episode':
          return (s.Alft_Activity_Rewatched(many, p), 'REPEATING');
        case 'read chapter':
          return (s.Alft_Activity_Read(many, p), 'CURRENT');
        case 'reread chapter':
          return (s.Alft_Activity_Reread(many, p), 'REPEATING');
      }
    }
    return switch (verb) {
      'completed' => (s.Als_Status_Completed, 'COMPLETED'),
      'dropped' => (s.Als_Status_Dropped, 'DROPPED'),
      'paused watching' || 'paused reading' => (s.Als_Status_Paused, 'PAUSED'),
      'plans to watch' => (s.Als_Status_Plans_Watch, 'PLANNING'),
      'plans to read' => (s.Als_Status_Plans_Read, 'PLANNING'),
      'rewatched' => (s.Als_Status_Rewatched, 'REPEATING'),
      'reread' => (s.Als_Status_Reread, 'REPEATING'),
      '' => null,
      _ => ([verb[0].toUpperCase() + verb.substring(1), if (p.isNotEmpty) p].join(' '), null),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final user = activity.user;
    final done = action(activity);
    final when = formatAnilistTime(activity.createdAt, now: now);
    final muted = TextStyle(color: scheme.onSurfaceVariant);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding + 10),
      onTap: () => openAnilistActivity(context, activity.id, initial: activity),
      leading: GestureDetector(
        onTap: user == null ? null : () => openAnilistUser(context, user.name),
        child: ClipOval(
          child: AppImage(
            url: user?.avatarUrl,
            width: 40,
            height: 40,
            placeholderColor: scheme.surfaceContainerHighest,
          ),
        ),
      ),
      title: Text(user?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text.rich(
        TextSpan(children: [
          if (done != null)
            TextSpan(text: done.$1, style: TextStyle(color: AppColors.of(context).statusOf(done.$2)?.color)),
          if (done != null && when.isNotEmpty) TextSpan(text: ' \u00b7 ', style: muted),
          if (when.isNotEmpty) TextSpan(text: when, style: muted),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
