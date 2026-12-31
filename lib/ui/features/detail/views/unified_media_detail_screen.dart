import 'package:flutter/material.dart';
import 'package:mywatchlist/data/repositories/media_detail_repository.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/models/media_detail_snapshot.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/features/detail/view_models/media_detail_view_model.dart';
import 'package:mywatchlist/ui/features/detail/widgets/cross_tracker_scores_bar.dart';

/// Unified, tracker-agnostic Media Detail screen using MAL's polished visual
/// language (collapsing cover/banner header, primary & cross-tracker scores,
/// expandable synopsis, genre/tag chips, info facts, and capability-gated
/// sections) backed by [MediaDetailViewModel] and [MediaDetailRepository].
class UnifiedMediaDetailScreen extends StatefulWidget {
  const UnifiedMediaDetailScreen({
    super.key,
    required this.viewModel,
    this.placeholderTitle,
    this.placeholderPosterUrl,
    this.onEditPressed,
    this.extraSectionsBuilder,
    this.trailingActions = const <Widget>[],
  });

  final MediaDetailViewModel viewModel;
  final String? placeholderTitle;
  final String? placeholderPosterUrl;
  final VoidCallback? onEditPressed;
  final List<Widget> Function(BuildContext context, MediaDetailSnapshot detail)?
      extraSectionsBuilder;
  final List<Widget> trailingActions;

  @override
  State<UnifiedMediaDetailScreen> createState() =>
      _UnifiedMediaDetailScreenState();
}

class _UnifiedMediaDetailScreenState extends State<UnifiedMediaDetailScreen> {
  bool _synopsisExpanded = false;

  @override
  void initState() {
    super.initState();
    if (widget.viewModel.detail == null && !widget.viewModel.loading) {
      widget.viewModel.load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.of(context);

    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final detail = widget.viewModel.detail;
        final title = detail?.title ?? widget.placeholderTitle ?? '';
        final posterUrl = detail?.posterUrl ?? widget.placeholderPosterUrl;
        final bannerUrl = detail?.bannerUrl ?? posterUrl;

        return Scaffold(
          floatingActionButton: widget.onEditPressed != null
              ? FloatingActionButton.extended(
                  onPressed: widget.onEditPressed,
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(s.Edit),
                )
              : null,
          body: RefreshIndicator(
            onRefresh: () async => widget.viewModel.load(forceRefresh: true),
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  pinned: true,
                  expandedHeight: 230,
                  actions: widget.trailingActions,
                  flexibleSpace: FlexibleSpaceBar(
                    collapseMode: CollapseMode.pin,
                    background: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (bannerUrl != null && bannerUrl.isNotEmpty)
                          AppImage(
                            url: bannerUrl,
                            fit: BoxFit.cover,
                            placeholderColor: scheme.surfaceContainerHighest,
                          )
                        else
                          ColoredBox(color: scheme.surfaceContainerHighest),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                scheme.surface.withValues(alpha: 0.25),
                                scheme.surface.withValues(alpha: 0.88),
                                scheme.surface,
                              ],
                              stops: const [0.0, 0.72, 1.0],
                            ),
                          ),
                        ),
                        PositionedDirectional(
                          start: 16,
                          end: 16,
                          bottom: 14,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: SizedBox(
                                  width: 92,
                                  height: 132,
                                  child: posterUrl != null && posterUrl.isNotEmpty
                                      ? AppImage(
                                          url: posterUrl,
                                          fit: BoxFit.cover,
                                          placeholderColor:
                                              scheme.surfaceContainerHigh,
                                        )
                                      : ColoredBox(
                                          color: scheme.surfaceContainerHigh,
                                          child: Icon(
                                            Icons.movie_outlined,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleLarge,
                                    ),
                                    if (detail?.englishTitle != null &&
                                        detail!.englishTitle!.isNotEmpty &&
                                        detail.englishTitle != title) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        detail.englishTitle!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        if (detail?.meanScore != null &&
                                            detail!.meanScore! > 0)
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.star_rounded,
                                                size: 16,
                                                color: scheme.primary,
                                              ),
                                              const SizedBox(width: 3),
                                              Text(
                                                detail.meanScore!
                                                    .toStringAsFixed(2),
                                                style: theme
                                                    .textTheme.titleSmall,
                                              ),
                                            ],
                                          ),
                                        if (detail?.mediaType != null &&
                                            detail!.mediaType!.isNotEmpty)
                                          Text(
                                            detail.mediaType!,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        if (detail?.status != null &&
                                            detail!.status!.isNotEmpty)
                                          Text(
                                            detail.status!,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (widget.viewModel.error != null && detail == null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(s.Stp_Failed),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () =>
                                widget.viewModel.load(forceRefresh: true),
                            child: Text(s.Stp_Retry),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (detail == null)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    sliver: SliverList.list(
                      children: [
                        if (detail.scoresBySource.length > 1) ...[
                          CrossTrackerScoresBar(
                            scoresBySource: detail.scoresBySource,
                            primarySource: detail.source,
                          ),
                          const SizedBox(height: 14),
                        ],
                        if (detail.nextAiringAt != null) ...[
                          _NextAiringBanner(
                            episode: detail.nextAiringEpisode,
                            airingAt: detail.nextAiringAt!,
                          ),
                          const SizedBox(height: 14),
                        ],
                        _InfoFactsRow(detail: detail),
                        if (detail.synopsis != null &&
                            detail.synopsis!.trim().isNotEmpty) ...[
                          const SizedBox(height: 18),
                          Text(
                            s.Synopsis,
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          GestureDetector(
                            onTap: () => setState(
                              () => _synopsisExpanded = !_synopsisExpanded,
                            ),
                            child: Text(
                              detail.synopsis!.trim(),
                              maxLines: _synopsisExpanded ? null : 5,
                              overflow: _synopsisExpanded
                                  ? TextOverflow.visible
                                  : TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                        if (detail.genres.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final genre in detail.genres)
                                Chip(
                                  label: Text(genre),
                                  visualDensity: VisualDensity.compact,
                                ),
                            ],
                          ),
                        ],
                        if (detail.tags.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final tag in detail.tags.take(12))
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainerHigh,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    tag,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (widget.extraSectionsBuilder != null)
                          ...widget.extraSectionsBuilder!(context, detail),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _InfoFactsRow extends StatelessWidget {
  const _InfoFactsRow({required this.detail});

  final MediaDetailSnapshot detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = <(String, String)>[
      if (detail.rank != null && detail.rank! > 0) ('Rank', '#${detail.rank}'),
      if (detail.popularity != null && detail.popularity! > 0)
        ('Popularity', '#${detail.popularity}'),
      if (detail.totalUnits != null && detail.totalUnits! > 0)
        (
          detail.kind == MediaKind.manga ? 'Chapters' : 'Episodes',
          '${detail.totalUnits}',
        ),
      if (detail.totalVolumes != null && detail.totalVolumes! > 0)
        ('Volumes', '${detail.totalVolumes}'),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 20,
      runSpacing: 10,
      children: [
        for (final (label, value) in items)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
              Text(value, style: theme.textTheme.titleSmall),
            ],
          ),
      ],
    );
  }
}

class _NextAiringBanner extends StatelessWidget {
  const _NextAiringBanner({required this.episode, required this.airingAt});

  final int? episode;
  final DateTime airingAt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final diff = airingAt.difference(DateTime.now());
    final when = diff.isNegative
        ? 'Aired'
        : diff.inDays > 0
            ? '${diff.inDays}d ${diff.inHours % 24}h'
            : '${diff.inHours}h ${diff.inMinutes % 60}m';
    final label = episode != null ? 'Ep $episode · $when' : when;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule_rounded, size: 16, color: scheme.primary),
          const SizedBox(width: 8),
          Text(label, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Convenience helper creating a [MediaDetailViewModel] and opening
/// [UnifiedMediaDetailScreen] for any tracker + optional secondary enrichment.
Future<void> openUnifiedMediaDetail(
  BuildContext context, {
  required AccountType primaryTracker,
  required MediaKind kind,
  required String primarySiteId,
  required Future<MediaDetailSnapshot> Function() primaryFetcher,
  Map<AccountType, Future<MediaDetailSnapshot?> Function(String siteId)>
      secondaryFetchers =
      const <AccountType, Future<MediaDetailSnapshot?> Function(String)>{},
  MediaDetailRepository? repository,
  String? placeholderTitle,
  String? placeholderPosterUrl,
  VoidCallback? onEditPressed,
}) {
  final vm = MediaDetailViewModel(
    repository: repository ?? MediaDetailRepository(),
    primaryTracker: primaryTracker,
    kind: kind,
    primarySiteId: primarySiteId,
    primaryFetcher: primaryFetcher,
    secondaryFetchers: secondaryFetchers,
  );
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => _OwnedUnifiedDetailHost(
        viewModel: vm,
        placeholderTitle: placeholderTitle,
        placeholderPosterUrl: placeholderPosterUrl,
        onEditPressed: onEditPressed,
      ),
    ),
  );
}

class _OwnedUnifiedDetailHost extends StatefulWidget {
  const _OwnedUnifiedDetailHost({
    required this.viewModel,
    this.placeholderTitle,
    this.placeholderPosterUrl,
    this.onEditPressed,
  });

  final MediaDetailViewModel viewModel;
  final String? placeholderTitle;
  final String? placeholderPosterUrl;
  final VoidCallback? onEditPressed;

  @override
  State<_OwnedUnifiedDetailHost> createState() =>
      _OwnedUnifiedDetailHostState();
}

class _OwnedUnifiedDetailHostState extends State<_OwnedUnifiedDetailHost> {
  @override
  void dispose() {
    widget.viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UnifiedMediaDetailScreen(
        viewModel: widget.viewModel,
        placeholderTitle: widget.placeholderTitle,
        placeholderPosterUrl: widget.placeholderPosterUrl,
        onEditPressed: widget.onEditPressed,
      );
}
