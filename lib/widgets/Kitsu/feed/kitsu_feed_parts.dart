import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuAuthor;
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_people.dart' show openKitsuUser;
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/avatar_widget.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

/// The building blocks of the Kitsu feed, post, group and discussion screens, in the look of
/// MyAnimeList's forum (round avatars, flat rows, centred messages), for Kitsu users: an avatar
/// opens the Kitsu profile.

/// "now", "5m", "3h", "2d", then the date in the app locale.
String formatKitsuTime(DateTime? time, {DateTime? now}) {
  if (time == null) return '';
  final s = S.current;
  final at = time.toLocal();
  final current = (now ?? DateTime.now()).toLocal();
  final diff = current.difference(at);
  if (diff.inMinutes < 1) return s.Als_Time_Now;
  if (diff.inHours < 1) return s.Als_Time_Minutes(diff.inMinutes);
  if (diff.inDays < 1) return s.Als_Time_Hours(diff.inHours);
  if (diff.inDays < 7) return s.Als_Time_Days(diff.inDays);
  final locale = Intl.getCurrentLocale();
  return (at.year == current.year ? DateFormat.MMMd(locale) : DateFormat.yMMMd(locale)).format(at);
}

/// Opens the Kitsu profile of user [id] (nothing without an id).
void openKitsuProfile(BuildContext context, {required String? id, required String name, String? slug}) {
  if (id == null || id.isEmpty) return;
  openKitsuUser(context, KitsuAuthor(id: id, name: name, slug: slug));
}

/// A round user picture, the kaomoji placeholder while it loads or without a picture. With a
/// [userId], a tap opens that Kitsu profile.
class KitsuUserAvatar extends StatelessWidget {
  const KitsuUserAvatar({super.key, required this.name, this.url, this.userId, this.slug, this.size = 40});

  final String name;
  final String? url;
  final String? userId;
  final String? slug;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const placeholder = PersonPlaceholder(radius: BorderRadius.zero);
    final circle = SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: AppImage.isNoPicture(url)
              ? placeholder
              : AppImage(
                  url: url,
                  width: size,
                  height: size,
                  person: true,
                  errorWidget: (_) => placeholder,
                  placeholder: (_) => placeholder,
                ),
        ),
      ),
    );
    if (userId == null || userId!.isEmpty) return circle;
    return Semantics(
      button: true,
      label: name,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openKitsuProfile(context, id: userId, name: name, slug: slug),
        child: circle,
      ),
    );
  }
}

/// Avatar, name and time of a post (MyAnimeList's post header): the picture and the name open
/// the Kitsu profile when [userId] is known. [subtitle] goes under the name ("in Group").
class KitsuByline extends StatelessWidget {
  final String name;
  final String? avatarUrl;
  final DateTime? at;
  final bool nsfw;
  final double avatarSize;
  final String? userId;
  final String? slug;
  final String? subtitle;
  final Widget? trailing;

  const KitsuByline({
    super.key,
    required this.name,
    this.avatarUrl,
    this.at,
    this.nsfw = false,
    this.avatarSize = 36,
    this.userId,
    this.slug,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final when = formatKitsuTime(at);
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final shown = name.trim().isEmpty ? S.current.Fc_User_Default : name;
    final nameRow = Row(
      children: [
        Flexible(
          child: Text(
            shown,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w600),
          ),
        ),
        if (when.isNotEmpty) ...[
          const SizedBox(width: 10),
          Text(when, maxLines: 1, style: muted),
        ],
        if (nsfw) ...[
          const SizedBox(width: 8),
          DecoratedBox(
            decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(6)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              child: Text(S.of(context).Kc_Nsfw_Badge,
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onErrorContainer)),
            ),
          ),
        ],
      ],
    );
    return Row(
      children: [
        KitsuUserAvatar(name: shown, url: avatarUrl, userId: userId, slug: slug, size: avatarSize),
        const SizedBox(width: 10),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: userId == null ? null : () => openKitsuProfile(context, id: userId, name: name, slug: slug),
            child: subtitle == null
                ? nameRow
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      nameRow,
                      Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                    ],
                  ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Hides [child] behind a tap while [hidden] (a spoiler or a sensitive post).
class KitsuReveal extends StatefulWidget {
  final bool hidden;
  final String label;
  final Widget child;
  const KitsuReveal({super.key, required this.hidden, required this.label, required this.child});

  @override
  State<KitsuReveal> createState() => _KitsuRevealState();
}

class _KitsuRevealState extends State<KitsuReveal> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.hidden || _shown) return widget.child;
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() => _shown = true),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
        child: Row(
          children: [
            Icon(Icons.visibility_off_outlined, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(widget.label,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kitsu's formatted body (HTML) when there is one, else the plain text.
class KitsuBody extends StatelessWidget {
  final String text;
  final String? html;
  final int? maxLines;
  const KitsuBody({super.key, required this.text, this.html, this.maxLines});

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    final html = this.html;
    if (maxLines != null || html == null || html.trim().isEmpty) {
      return Text(text.trim(),
          style: style, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis);
    }
    return HtmlWidget(
      html,
      textStyle: style,
      onTapUrl: (url) {
        openLink(context, url);
        return true;
      },
    );
  }
}

/// Spoiler and sensitive-content guard around a post body.
class KitsuGuardedBody extends StatelessWidget {
  final String text;
  final String? html;
  final bool isSpoiler;
  final bool isNsfw;
  final int? maxLines;
  const KitsuGuardedBody({
    super.key,
    required this.text,
    this.html,
    this.isSpoiler = false,
    this.isNsfw = false,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return KitsuReveal(
      hidden: isSpoiler || isNsfw,
      label: isNsfw ? s.Kc_Nsfw_Hidden : s.Kc_Spoiler_Hidden,
      child: KitsuBody(text: text, html: html, maxLines: maxLines),
    );
  }
}

/// A centred icon, title and optional Retry button; scrollable so a pull to refresh still
/// works over it. [top] puts it right under what is above (a search field).
class KitsuStateMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool top;
  final bool scrollable;
  const KitsuStateMessage({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    this.top = false,
    this.scrollable = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: scheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(title,
              textAlign: TextAlign.center, style: theme.textTheme.titleMedium?.copyWith(color: scheme.onSurface)),
          if (body != null) ...[
            const SizedBox(height: 8),
            Text(body!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ],
          if (onAction != null && actionLabel != null) ...[
            const SizedBox(height: 20),
            FilledButton.tonalIcon(
              onPressed: onAction,
              icon: const Icon(Icons.refresh),
              label: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
    final alignment = top ? Alignment.topCenter : Alignment.center;
    if (!scrollable) return Align(alignment: alignment, child: content);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: constraints.hasBoundedHeight ? constraints.maxHeight : 0,
            minWidth: constraints.hasBoundedWidth ? constraints.maxWidth : 0,
          ),
          child: Align(alignment: alignment, child: content),
        ),
      ),
    );
  }
}

/// Placeholder rows while a list loads (a few rows in a column, never a long list).
class KitsuSkeleton extends StatelessWidget {
  const KitsuSkeleton({super.key, this.count = 6, this.rowHeight = 88, this.round = true});

  final int count;
  final double rowHeight;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final shape = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double height, {double? width}) => Container(
          height: height,
          width: width,
          decoration: BoxDecoration(color: shape, borderRadius: BorderRadius.circular(6)),
        );
    return ShimmerColor(
      SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            for (var i = 0; i < count; i++)
              SizedBox(
                height: rowHeight,
                child: Row(
                  children: [
                    if (round) ...[
                      Container(width: 40, height: 40, decoration: BoxDecoration(color: shape, shape: BoxShape.circle)),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [bar(14), const SizedBox(height: 8), bar(10, width: 140)],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A small icon and text pill (members, comments…).
class KitsuStatChip extends StatelessWidget {
  const KitsuStatChip({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small pill (a title, a group) on a tonal background.
class KitsuTag extends StatelessWidget {
  const KitsuTag({super.key, required this.label, this.onTap, this.icon});

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 12, color: scheme.onSecondaryContainer),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSecondaryContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Counts under a post: likes and comments.
class KitsuCounts extends StatelessWidget {
  final int likes;
  final int comments;
  const KitsuCounts({super.key, required this.likes, required this.comments});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Row(
      children: [
        KitsuStatChip(icon: Icons.favorite_border, label: s.Kc_Like_Count(likes)),
        const SizedBox(width: 6),
        KitsuStatChip(icon: Icons.mode_comment_outlined, label: s.Kc_Comment_Count(comments)),
      ],
    );
  }
}

/// The spinner or retry row at the end of a paged list.
class KitsuListFooter extends StatelessWidget {
  final bool loading;
  final bool failed;
  final VoidCallback onRetry;
  const KitsuListFooter({super.key, required this.loading, required this.failed, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: loading
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3))
            : failed
                ? TextButton(onPressed: onRetry, child: Text(S.of(context).Kc_Retry))
                : const SizedBox.shrink(),
      ),
    );
  }
}
