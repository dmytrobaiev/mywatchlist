import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_thread_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_thread_composer.dart'
    show anilistCategoryName;
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart' show formatAnilistTime;

/// A category name of a thread row in the app language.
String _categoryLabel(String name) {
  for (final c in AnilistForumCategory.all) {
    if (c.name == name) return anilistCategoryName(c);
  }
  return name;
}

/// One AniList forum thread as a MyAnimeList topic row: a regular-weight title (pinned and
/// locked marks before it), one meta line (category, author, last reply) on the left and the
/// reply count on the right, a divider under it. A tap opens the thread page; a long press
/// shows its views and likes.
class AnilistThreadTile extends StatelessWidget {
  final AnilistThread thread;

  const AnilistThreadTile({super.key, required this.thread});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final s = S.of(context);
    final replied = thread.repliedAt;
    final meta = [
      if (thread.categories.isNotEmpty) _categoryLabel(thread.categories.first),
      if (thread.author != null) thread.author!,
      if (replied != null) formatAnilistTime(replied),
    ].join(' \u00b7 ');
    final metaStyle = theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => openAnilistThread(context, thread.id),
        child: DecoratedBox(
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant))),
          child: Tooltip(
            message: [s.Al_Views(thread.viewCount), s.Als_Likes_Count(thread.likeCount)].join(' \u00b7 '),
            triggerMode: TooltipTriggerMode.longPress,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(children: [
                      if (thread.sticky)
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(end: 4),
                            child: Icon(Icons.push_pin_outlined, size: 16, color: cs.primary, semanticLabel: s.Als_Pinned),
                          ),
                        ),
                      TextSpan(text: thread.title),
                    ]),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(color: cs.onSurface, fontWeight: FontWeight.w400),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(child: Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: metaStyle)),
                      if (thread.locked) ...[
                        Icon(Icons.lock_outline, size: 14, color: cs.onSurfaceVariant, semanticLabel: s.Als_Locked),
                        const SizedBox(width: 8),
                      ],
                      Text(s.Al_Replies(thread.replyCount), style: metaStyle),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
