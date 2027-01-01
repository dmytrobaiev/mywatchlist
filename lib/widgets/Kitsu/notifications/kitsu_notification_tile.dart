import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_post_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_notifications_service.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_rows.dart' show kitsuTimeAgo;
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/avatar_widget.dart';

/// The sentence of [n] in the app language, split in the part to show in bold (the person,
/// with "and 3 others" for a group; empty for a new episode) and the rest.
({String lead, String text}) describeKitsuNotification(KitsuNotification n, S s) {
  final name = n.user?.name ?? '';
  final lead = n.others > 0 ? '$name ${s.Ksh_And_Others(n.others)}' : name;
  final title = n.mediaTitle ?? s.Aln_Unknown_Title;
  return switch (n.kind) {
    KitsuNotificationKind.follow => (lead: lead, text: s.Aln_Following),
    KitsuNotificationKind.postMention => (lead: lead, text: s.Ksh_Notif_Post_Mention),
    KitsuNotificationKind.commentMention => (lead: lead, text: s.Ksh_Notif_Comment_Mention),
    KitsuNotificationKind.reply => (lead: lead, text: s.Ksh_Notif_Reply),
    KitsuNotificationKind.postLike => (lead: lead, text: s.Ksh_Notif_Post_Like),
    KitsuNotificationKind.commentLike => (lead: lead, text: s.Ksh_Notif_Comment_Like),
    KitsuNotificationKind.reactionVote => (lead: lead, text: s.Ksh_Notif_Reaction_Vote),
    KitsuNotificationKind.invited => (lead: lead, text: s.Ksh_Notif_Invited),
    KitsuNotificationKind.aired => (
        lead: '',
        text: n.unitNumber == null
            ? s.Ksh_Notif_Aired_Title(title)
            : n.mediaKind?.name == 'manga'
                ? s.Ksh_Notif_Aired_Chapter(n.unitNumber!, title)
                : s.Ksh_Notif_Aired_Episode(n.unitNumber!, title),
      ),
    KitsuNotificationKind.other => (lead: lead, text: s.Ksh_Notif_Other),
  };
}

/// Opens what [n] is about inside the app: the post (mentions, replies, likes), the title (a
/// new episode, a voted reaction), else the person's Kitsu profile.
Future<void> openKitsuNotification(BuildContext context, KitsuNotification n) async {
  final postId = n.postId;
  if (n.kind.isPost && postId != null) {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => KitsuPostPage(postId: postId)));
    return;
  }
  final mediaId = n.mediaId;
  final kind = n.mediaKind;
  if (mediaId != null && kind != null) {
    return openKitsuTitle(context, kind: kind, id: mediaId, title: n.mediaTitle, posterUrl: n.posterUrl);
  }
  final user = n.user;
  if (user != null) {
    return AppRoutes.openUserProfile(context, tracker: AccountType.kitsu, username: user.id);
  }
}

/// One row of the inbox in MyAnimeList's inbox look: the person's picture (or the title's
/// poster), the sentence (bold while unread), the text of the post and the time (accent while
/// unread) on a tinted row until it is read. A tap opens its target.
class KitsuNotificationTile extends StatelessWidget {
  const KitsuNotificationTile({super.key, required this.notification, this.onOpen});

  final KitsuNotification notification;

  /// Called on tap instead of the default navigation (the page marks the row read first).
  final VoidCallback? onOpen;

  static const double _size = 44;

  Widget _leading(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final n = notification;
    if (n.kind.hasUser) {
      final url = n.user?.avatarUrl;
      return AvatarWidget(url: url, isNetworkImage: url != null, height: _size, width: _size);
    }
    return AppImage(
      url: n.posterUrl,
      width: _size,
      height: _size * 1.4,
      borderRadius: BorderRadius.circular(6),
      placeholderColor: scheme.secondaryContainer,
      errorWidget: (_) => ColoredBox(
        color: scheme.secondaryContainer,
        child: Icon(Icons.live_tv_outlined, color: scheme.onSecondaryContainer),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.of(context);
    final n = notification;
    final unread = !n.isRead;
    final sentence = describeKitsuNotification(n, s);
    final excerpt = n.excerpt?.replaceAll(RegExp(r'\s+'), ' ');
    final time = kitsuTimeAgo(n.time);
    return Semantics(
      label: unread ? s.Aln_Unread : null,
      child: Material(
        color: unread ? scheme.secondaryContainer.withValues(alpha: 0.35) : Colors.transparent,
        child: InkWell(
          onTap: onOpen ?? () => openKitsuNotification(context, n),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _leading(context),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(children: [
                          if (sentence.lead.isNotEmpty)
                            TextSpan(text: '${sentence.lead} ', style: const TextStyle(fontWeight: FontWeight.w700)),
                          TextSpan(text: sentence.text),
                        ]),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: unread ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      if (excerpt != null && excerpt.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          excerpt,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                      if (time.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          time,
                          style: theme.textTheme.labelSmall
                              ?.copyWith(color: unread ? scheme.primary : scheme.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
