import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart' as smf;
import 'package:mywatchlist/widgets/Simkl/search/simkl_search_controller.dart';
import 'package:mywatchlist/widgets/Simkl/search/simkl_search_history.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Material 3 search input shared by [SimklExplorePage] and [SimklSearchScreen].
class SimklSearchField extends StatelessWidget {
  const SimklSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    this.focusNode,
    this.autofocus = false,
    this.hintText,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final String? hintText;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SearchBar(
      controller: controller,
      focusNode: focusNode,
      autoFocus: autofocus,
      hintText: hintText ?? s.Sk_Search_Hint,
      leading: const Icon(Icons.search_rounded),
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
      textInputAction: TextInputAction.search,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      trailing: [
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            if (value.text.isEmpty) return const SizedBox.shrink();
            return IconButton(
              tooltip: s.UserList_Clear,
              icon: const Icon(Icons.close_rounded),
              onPressed: onClear,
            );
          },
        ),
      ],
    );
  }
}

/// Horizontal chip bar for filtering Simkl search results by kind and list membership.
class SimklSearchFilterBar extends StatelessWidget {
  const SimklSearchFilterBar({
    super.key,
    required this.controller,
  });

  final SimklSearchController controller;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final chips = <Widget>[
      for (final kind in SimklSearchKind.values)
        ChoiceChip(
          label: Text(kind.label(s)),
          selected: controller.kind == kind,
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          onSelected: (_) => controller.setKind(kind),
        ),
      if (controller.listById.isNotEmpty)
        FilterChip(
          label: Text(s.Sks_Hide_In_List),
          selected: controller.hideInMyList,
          visualDensity: VisualDensity.compact,
          onSelected: controller.setHideInMyList,
        ),
    ];
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 15),
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => Center(child: chips[i]),
      ),
    );
  }
}

/// Recent Simkl search queries rendered as removable chips with a Clear action.
class SimklSearchHistorySection extends StatelessWidget {
  const SimklSearchHistorySection({
    super.key,
    required this.history,
    required this.onSelect,
  });

  final SimklSearchHistory history;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        final queries = history.queries;
        if (queries.isEmpty) return const SizedBox.shrink();
        final s = S.of(context);
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(15, 8, 15, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.Sks_Recent_Searches,
                      style: theme.textTheme.titleSmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  TextButton(
                    onPressed: () => unawaited(history.clear()),
                    child: Text(s.Sks_Clear_History),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in queries)
                    InputChip(
                      avatar: Icon(Icons.history_rounded, size: 18, color: scheme.onSurfaceVariant),
                      label: Text(q),
                      onPressed: () => onSelect(q),
                      deleteButtonTooltipMessage: s.Sks_Remove_History_Item(q),
                      onDeleted: () => unawaited(history.remove(q)),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One Simkl search result row: poster, title, romaji subtitle, type/year/episodes metadata,
/// Simkl rating & rank chips, and the user's local list badge when present.
class SimklSearchResultTile extends StatelessWidget {
  const SimklSearchResultTile({
    super.key,
    required this.media,
    required this.onTap,
    this.entry,
  });

  final SimklMedia media;
  final ListEntryView? entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final romaji = media.titleRomaji;
    final showRomaji = romaji != null && romaji.toLowerCase() != media.title.toLowerCase();
    final meta = _metaLine(s);
    final status = entry?.status;
    return Semantics(
      button: true,
      label: media.title,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppImage(
                url: media.posterUrl,
                width: 64,
                height: 96,
                borderRadius: BorderRadius.circular(10),
                placeholderColor: scheme.surfaceContainerHighest,
                semanticLabel: media.title,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      media.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    if (showRomaji)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          romaji,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    if (meta != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    if (media.rating != null || media.rank != null || status != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (media.rating != null)
                              _Pill(
                                background: colors.score.container,
                                foreground: colors.score.onContainer,
                                icon: Icons.star_rounded,
                                label: smf.SimklFormat.score(media.rating!),
                              ),
                            if (media.rank != null)
                              _Pill(
                                background: scheme.surfaceContainerHighest,
                                foreground: scheme.onSurfaceVariant,
                                label: '#${media.rank}',
                              ),
                            if (status != null)
                              _Pill(
                                background: status.colors(context).container,
                                foreground: status.colors(context).onContainer,
                                label: _listBadgeLabel(status, entry!),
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
    );
  }

  String? _metaLine(S s) {
    final typeLabel = smf.SimklFormat.type(media.animeType);
    final eps = media.totalEpisodes;
    final parts = <String>[
      if (typeLabel != null) typeLabel,
      if (media.year != null) '${media.year}',
      if (eps != null && eps > 0) s.Sks_Episodes_Count(eps),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  String _listBadgeLabel(ListEntryStatus status, ListEntryView listEntry) {
    final base = status.label(isAnime: true);
    if (listEntry.total > 0) return '$base · ${listEntry.progress}/${listEntry.total}';
    if (listEntry.progress > 0) return '$base · ${listEntry.progress}';
    return base;
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.background,
    required this.foreground,
    required this.label,
    this.icon,
  });

  final Color background;
  final Color foreground;
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: foreground),
              const SizedBox(width: 3),
            ],
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Loading placeholder rows for Simkl search results (single shared shimmer ticker).
class SimklSearchLoadingSkeleton extends StatelessWidget {
  const SimklSearchLoadingSkeleton({super.key, this.itemCount = 6});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ShimmerColor(
      Column(
        children: [
          for (var i = 0; i < itemCount; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
                    child: const SizedBox(width: 64, height: 96),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        DecoratedBox(
                          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
                          child: const SizedBox(height: 16, width: double.infinity),
                        ),
                        const SizedBox(height: 8),
                        DecoratedBox(
                          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
                          child: const SizedBox(height: 12, width: 140),
                        ),
                        const SizedBox(height: 12),
                        DecoratedBox(
                          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
                          child: const SizedBox(height: 18, width: 64),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Builds the result slivers for [controller]: loading, error, empty, filtered-empty,
/// or a lazy sliver list / grid of results.
List<Widget> buildSimklSearchResultSlivers(
  BuildContext context, {
  required SimklSearchController controller,
  required ValueChanged<SimklMedia> onTap,
  bool gridView = false,
}) {
  final s = S.of(context);
  switch (controller.phase) {
    case SimklSearchPhase.idle:
      return const [];
    case SimklSearchPhase.loading:
      return const [
        SliverToBoxAdapter(child: SimklSearchLoadingSkeleton()),
      ];
    case SimklSearchPhase.failed:
      return [
        SliverToBoxAdapter(
          child: HomeMessage(
            icon: Icons.cloud_off_outlined,
            text: s.Sk_Load_Failed,
            actionLabel: s.Hw_Retry,
            onAction: () => unawaited(controller.retry()),
          ),
        ),
      ];
    case SimklSearchPhase.ready:
      final items = controller.results;
      if (items.isEmpty) {
        if (controller.rawResults.isNotEmpty && controller.hasFilters) {
          return [
            SliverToBoxAdapter(
              child: HomeMessage(
                icon: Icons.filter_list_off_rounded,
                text: s.Sks_Filter_Empty,
                actionLabel: s.Sks_Show_All,
                onAction: controller.resetFilters,
              ),
            ),
          ];
        }
        return [
          SliverToBoxAdapter(
            child: HomeMessage(
              icon: Icons.search_off_rounded,
              text: s.Sk_Search_Empty(controller.query),
            ),
          ),
        ];
      }
      final scheme = Theme.of(context).colorScheme;
      final theme = Theme.of(context);
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 2, 15, 6),
            child: Text(
              s.Sks_Results_Count(items.length),
              style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ),
        if (gridView)
          SimklMediaGrid(items: items, onTap: onTap)
        else
          SliverList.builder(
            itemCount: items.length,
            itemBuilder: (context, i) {
              final media = items[i];
              return SimklSearchResultTile(
                media: media,
                entry: controller.listById[media.simklId],
                onTap: () => onTap(media),
              );
            },
          ),
      ];
  }
}
