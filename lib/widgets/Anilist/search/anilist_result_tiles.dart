import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_entry_editor.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_entry.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart' show anilistErrorText;
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_links.dart';
import 'package:mywatchlist/screens/search/search_tiles.dart' show SearchStatusCircleButton;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/user/sync/sync_entry.dart';

/// The colour of an AniList score (0-100), anilist.co's scale: under 50 red, under 75 amber,
/// else green.
AppColorRole anilistScoreRole(BuildContext context, int score) {
  final colors = AppColors.of(context);
  if (score < 50) return colors.danger;
  if (score < 75) return colors.warning;
  return colors.success;
}

/// `82%` in the colour of the score, with a face like anilist.co.
class AnilistScoreLabel extends StatelessWidget {
  final int score;
  final TextStyle? style;
  const AnilistScoreLabel({super.key, required this.score, this.style});

  @override
  Widget build(BuildContext context) {
    final color = anilistScoreRole(context, score).color;
    final icon = score < 50
        ? Icons.sentiment_dissatisfied_rounded
        : score < 75
            ? Icons.sentiment_neutral_rounded
            : Icons.sentiment_satisfied_alt_rounded;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 3),
        Text('$score%',
            style: (style ?? Theme.of(context).textTheme.bodySmall)
                ?.copyWith(color: color, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

/// `TV · 28 eps · 2023` (anime) or `Manga · 120 ch · 2019`.
String anilistTypeLine(AnilistSearchMedia item) {
  final m = item.media;
  final s = S.current;
  final length = m.isAnime
      ? (m.episodes != null && m.episodes! > 0
          ? (m.format == 'MOVIE' && item.duration != null && item.duration! > 0
              ? s.Als_Minutes_Short(item.duration!)
              : s.Srch_Episodes_Short(m.episodes!))
          : null)
      : (m.chapters != null && m.chapters! > 0
          ? s.Als_Chapters_Short(m.chapters!)
          : item.volumes != null && item.volumes! > 0
              ? s.Srch_Volumes_Short(item.volumes!)
              : null);
  final year = item.startYear ?? m.seasonYear;
  return [
    if (m.format != null) AnilistLabels.format(m.format!),
    if (length != null) length,
    if (year != null) '$year',
  ].join(' · ');
}

/// The signed-in user's status badge of [entry].
class AnilistStatusBadge extends StatelessWidget {
  final AnilistListEntry entry;
  final bool anime;
  const AnilistStatusBadge({super.key, required this.entry, required this.anime});

  @override
  Widget build(BuildContext context) {
    final role = AppColors.of(context).statusOf(entry.status) ??
        AppColorRole(
          color: Theme.of(context).colorScheme.primary,
          onColor: Theme.of(context).colorScheme.onPrimary,
          container: Theme.of(context).colorScheme.primaryContainer,
          onContainer: Theme.of(context).colorScheme.onPrimaryContainer,
        );
    return DecoratedBox(
      decoration: BoxDecoration(color: role.container, borderRadius: BorderRadius.circular(6)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          AnilistLabels.listStatus(entry.status, anime: anime),
          maxLines: 1,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: role.onContainer),
        ),
      ),
    );
  }
}

/// Opens AniList's own editor (`showAnilistEntryEditor`, every field of
/// `SaveMediaListEntry`) on [item]: the whole entry and the account's list settings are read
/// first (one request), then the sheet opens. Answers the title with the saved entry, null
/// when nothing changed or the read failed (its message in a snackbar).
Future<AnilistSearchMedia?> editAnilistSearchEntry(
  BuildContext context,
  AnilistSearchMedia item, {
  AnilistMediaDetailService? service,
  Future<AnilistEditResult?> Function(BuildContext context, AnilistEditTarget target)? editor,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final AnilistEditTarget target;
  try {
    target = await (service ?? AnilistMediaDetailService.instance).editTarget(item.id);
  } catch (e) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(anilistErrorText(e))));
    return null;
  }
  if (!context.mounted) return null;
  final result = await editAnilistTitleEntry(context, target, editor: editor);
  switch (result) {
    case null:
      return null;
    case AnilistEditRemoved():
      return item.withEntry(null);
    case AnilistEditSaved(detail: final d):
      final status = d.status;
      if (status == null) return item.withEntry(null);
      return item.withEntry(AnilistListEntry(id: d.entryId, status: status, json: {
        'id': d.entryId,
        'status': status,
        'score': d.scoreRaw / 10,
        'progress': d.progress,
        'progressVolumes': d.progressVolumes,
        'repeat': d.repeat,
        'notes': d.notes,
        'startedAt': SyncDates.toFuzzy(d.startedAt),
        'completedAt': SyncDates.toFuzzy(d.completedAt),
      }));
  }
}

/// [saved] as the entry a result row keeps (and the editor reads next time).
AnilistListEntry? anilistEntryOf(SyncEntry saved, {int fallbackId = 0}) {
  final status = saved.status == null ? null : StatusMaps.toTracker(saved.status!, AccountType.anilist);
  if (status == null) return null;
  final id = int.tryParse(saved.entryId ?? '') ?? fallbackId;
  return AnilistListEntry(id: id, status: status, json: {
    'id': id,
    'status': status,
    'score': saved.score,
    'progress': saved.progress,
    'progressVolumes': saved.volumes,
    'repeat': saved.repeat,
    'notes': saved.notes,
    'startedAt': SyncDates.toFuzzy(saved.startDate),
    'completedAt': SyncDates.toFuzzy(saved.finishDate),
  });
}

NumberFormat _compact() => NumberFormat.compact(locale: Intl.getCurrentLocale());

/// A search result as a Niro-style list card (#09): rounded surface card,
/// poster with bottom-left score overlay, title, format pill + length/year,
/// members count, and right circular status or `+` quick-add button.
class AnilistResultRow extends StatelessWidget {
  static const double height = 148;

  final AnilistSearchMedia item;

  /// Position in the results (0 based).
  final int index;

  /// Shows the circular status / `+` quick-add button (signed in to AniList).
  final bool editable;
  final ValueChanged<AnilistSearchMedia>? onEdited;

  const AnilistResultRow({
    super.key,
    required this.item,
    required this.index,
    this.editable = false,
    this.onEdited,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    final muted = cs.onSurfaceVariant;
    final m = item.media;
    final members = m.popularity ?? 0;
    final formatLabel = m.format != null ? AnilistLabels.format(m.format!) : null;
    final subParts = [
      if (m.isAnime && m.episodes != null && m.episodes! > 0)
        S.current.Srch_Episodes_Short(m.episodes!)
      else if (!m.isAnime && m.chapters != null && m.chapters! > 0)
        S.current.Als_Chapters_Short(m.chapters!),
      if ((item.startYear ?? m.seasonYear) != null) '${item.startYear ?? m.seasonYear}',
    ].join(', ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openAnilistSearchTitle(context,
              category: m.category, id: m.id, title: m.title, coverUrl: m.coverUrl),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 84,
                  height: 118,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AppImage(
                        url: m.coverUrl,
                        width: 84,
                        height: 118,
                        borderRadius: BorderRadius.circular(10),
                        placeholderColor: cs.surfaceContainerHighest,
                        errorWidget: (_) => ColoredBox(
                          color: cs.surfaceContainerHighest,
                          child: Icon(Icons.image_not_supported_outlined, color: muted),
                        ),
                      ),
                      if (item.score != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: const BorderRadius.vertical(
                                bottom: Radius.circular(10),
                              ),
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.78),
                                ],
                              ),
                            ),
                            padding: const EdgeInsets.fromLTRB(6, 12, 6, 5),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star_rounded, size: 13, color: Colors.white),
                                const SizedBox(width: 3),
                                Text(
                                  '${item.score}%',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 118,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              m.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (formatLabel != null)
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: colors.danger.color.withValues(alpha: 0.24),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      child: Text(
                                        formatLabel,
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: cs.onSurface,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (subParts.isNotEmpty)
                                  Text(
                                    subParts,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        if (members > 0)
                          Row(
                            children: [
                              Icon(Icons.people_outline_rounded, size: 15, color: muted),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _compact().format(members),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
                if (editable) ...[
                  const SizedBox(width: 8),
                  SearchStatusCircleButton(
                    status: item.entry?.status,
                    size: 40,
                    onTap: () async {
                      final edited = await editAnilistSearchEntry(context, item);
                      if (edited != null) onEdited?.call(edited);
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A search result as a Niro-style 2-column grid card (#10): cover with bottom
/// gradient scrim (score, members, circular status / `+` button), title & type below.
class AnilistResultCard extends StatelessWidget {
  final AnilistSearchMedia item;
  final bool editable;
  final ValueChanged<AnilistSearchMedia>? onEdited;

  const AnilistResultCard({
    super.key,
    required this.item,
    this.editable = false,
    this.onEdited,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final m = item.media;
    final members = m.popularity ?? 0;
    final formatLabel = m.format != null ? AnilistLabels.format(m.format!) : null;
    final year = item.startYear ?? m.seasonYear;
    final caption = [
      if (formatLabel != null) formatLabel,
      if (year != null) '$year',
    ].join(' | ');

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => openAnilistSearchTitle(context,
          category: m.category, id: m.id, title: m.title, coverUrl: m.coverUrl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppImage(
                    url: m.coverUrl,
                    fit: BoxFit.cover,
                    placeholderColor: cs.surfaceContainerHighest,
                    errorWidget: (_) => ColoredBox(
                      color: cs.surfaceContainerHighest,
                      child: Icon(Icons.image_not_supported_outlined, color: cs.onSurfaceVariant),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.85),
                          ],
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(8, 22, 8, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (item.score != null)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.star_rounded,
                                          size: 14, color: Colors.white),
                                      const SizedBox(width: 3),
                                      Text(
                                        '${item.score}%',
                                        style: theme.textTheme.labelMedium?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                if (members > 0) ...[
                                  const SizedBox(height: 2),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.people_outline_rounded,
                                        size: 12,
                                        color: Colors.white.withValues(alpha: 0.85),
                                      ),
                                      const SizedBox(width: 3),
                                      Flexible(
                                        child: Text(
                                          _compact().format(members),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            color: Colors.white.withValues(alpha: 0.85),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (editable)
                            SearchStatusCircleButton(
                              status: item.entry?.status,
                              size: 34,
                              onDarkOverlay: true,
                              onTap: () async {
                                final edited = await editAnilistSearchEntry(context, item);
                                if (edited != null) onEdited?.call(edited);
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            m.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (caption.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

/// A character, staff member, studio or user of the search. Fixed height.
class AnilistHitRow extends StatelessWidget {
  static const double height = 84;

  final AnilistSearchHit hit;
  const AnilistHitRow({super.key, required this.hit});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = cs.onSurfaceVariant;
    final round = hit.kind == AnilistSearchKind.users;
    final second = [
      if (hit.nativeName != null) hit.nativeName!,
      if (hit.detail != null) hit.detail!,
    ].join(' · ');
    final picture = hit.kind == AnilistSearchKind.studios
        ? SizedBox(
            width: 52,
            height: 72,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.movie_creation_outlined, color: muted),
            ),
          )
        : AppImage(
            url: hit.imageUrl,
            width: round ? 56 : 52,
            height: round ? 56 : 72,
            borderRadius: BorderRadius.circular(round ? 28 : 8),
            placeholderColor: cs.surfaceContainerHighest,
            errorWidget: (_) => ColoredBox(
              color: cs.surfaceContainerHighest,
              child: Icon(Icons.person_outline_rounded, color: muted),
            ),
          );
    return InkWell(
      onTap: () => openAnilistSearchHit(context, hit),
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              SizedBox(width: 56, child: Center(child: picture)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(hit.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w400)),
                    if (second.isNotEmpty)
                      Text(second,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                  ],
                ),
              ),
              if (hit.favourites != null && hit.favourites! > 0) ...[
                Icon(Icons.favorite_rounded, size: 16, color: AppColors.of(context).danger.color),
                const SizedBox(width: 4),
                Text(_compact().format(hit.favourites), style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
