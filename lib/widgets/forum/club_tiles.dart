import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/MAL/models/club/club_data.dart';
import 'package:mywatchlist/widgets/forum/forum_common.dart';

/// A club member: picture, name and, for staff, their position. Tapping opens the quick profile.
class ClubMemberTile extends StatelessWidget {
  const ClubMemberTile({super.key, required this.member, this.position});

  final ClubMember member;
  final String? position;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = member.username ?? '';
    return ListTile(
      onTap: () => openForumUser(context, name),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: ForumAvatar(username: name, url: member.imageUrl, size: 48, tappable: false),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: scheme.onSurface),
      ),
      trailing: position == null ? null : StaffBadge(position!),
    );
  }
}

/// A club comment: author, date, staff position and the comment's HTML.
class ClubCommentTile extends StatelessWidget {
  const ClubCommentTile({super.key, required this.comment, this.position});

  final ClubComment comment;
  final String? position;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = comment.by?.username ?? '';
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ForumAvatar(username: name, url: comment.by?.imageUrl, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: () => openForumUser(context, name),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    if (comment.longAgo != null && comment.longAgo!.isNotEmpty)
                      Text(
                        comment.longAgo!,
                        style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              if (position != null) ...[
                const SizedBox(width: 8),
                StaffBadge(position!),
              ],
            ],
          ),
          if (comment.content != null && comment.content!.isNotEmpty) ...[
            const SizedBox(height: 10),
            MalHtmlBody(comment.content!, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface)),
          ],
        ],
      ),
    );
  }
}
