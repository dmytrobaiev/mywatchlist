import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_section_prefs.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart' show AnilistListEntry;
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart' show AnilistScoreFormat;
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_format.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/custombutton.dart';

/// Title row (name, trailing widget, "view all" arrow) above a section body; the first section
/// has none (the MAL page's frame).
class AnilistSectionFrame extends StatelessWidget {
  final AnilistDetailSection section;
  final bool isFirst;

  const AnilistSectionFrame({super.key, required this.section, required this.isFirst});

  static const double _pad = anilistDetailPadding;

  @override
  Widget build(BuildContext context) {
    final onViewAll = section.onViewAll;
    final trailing = section.trailing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isFirst)
          Padding(
            padding: const EdgeInsets.only(left: _pad + 10, top: 25, right: _pad + 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(section.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22)),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing],
                if (onViewAll != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, right: _pad),
                    child: PlainButton(
                      key: ValueKey('anilist-view-all-${section.type.name}'),
                      padding: const EdgeInsets.symmetric(horizontal: _pad),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      onPressed: () => onViewAll(context),
                      child: Icon(Icons.arrow_forward, semanticLabel: S.current.Smp_View_All),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 20),
        section.child,
      ],
    );
  }
}

/// Opens the "Customize sections" sheet of the AniList title page: reorder with the handle,
/// show or hide with the switch. Each change is saved at once in AniList's own preference,
/// which the open page follows.
Future<void> showAnilistSectionsCustomizer(BuildContext context, {AnilistSectionPrefs? prefs}) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AnilistSectionsCustomizer(prefs: prefs ?? AnilistSectionPrefs.instance),
    );

class AnilistSectionsCustomizer extends StatefulWidget {
  final AnilistSectionPrefs prefs;

  const AnilistSectionsCustomizer({super.key, required this.prefs});

  @override
  State<AnilistSectionsCustomizer> createState() => _AnilistSectionsCustomizerState();
}

class _AnilistSectionsCustomizerState extends State<AnilistSectionsCustomizer> {
  late List<AnilistSectionPref> _items = List.of(widget.prefs.sections.value);

  void _save(List<AnilistSectionPref> items) {
    setState(() => _items = items);
    widget.prefs.save(items);
  }

  void _reorder(int oldIndex, int newIndex) {
    final items = List.of(_items);
    if (newIndex > oldIndex) newIndex -= 1;
    items.insert(newIndex, items.removeAt(oldIndex));
    _save(items);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final theme = Theme.of(context);
    final shown = _items.where((t) => t.visible).length;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 12, 4),
            child: Row(
              children: [
                Expanded(child: Text(s.Dh_Customize, style: theme.textTheme.titleLarge)),
                TextButton(
                    onPressed: () => _save(List.of(AnilistSectionPrefs.defaults)), child: Text(s.Dh_Customize_Reset)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 8),
            child: Text(
              '${s.Dh_Customize_Hint}\n${s.Dh_Customize_Count(shown, _items.length)}',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: _items.length,
              onReorder: _reorder,
              itemBuilder: (context, index) {
                final item = _items[index];
                return SwitchListTile(
                  key: ValueKey(item.type),
                  value: item.visible,
                  onChanged: (v) => _save(List.of(_items)..[index] = item.copyWith(visible: v)),
                  title: Text(anilistSectionLabel(item.type)),
                  secondary: ReorderableDragStartListener(
                    index: index,
                    child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle)),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(s.Dh_Done)),
          ),
        ],
      ),
    );
  }
}

/// The list button of the page (the MAL page's FAB): spinner while the page loads, the
/// AniList status with its icon and the user's score in their format, shrinking to the icon
/// once scrolled; "Add to list" off the list.
Widget buildAnilistDetailFab({
  required bool loading,
  required bool isAnime,
  required AnilistListEntry? entry,
  required AnilistScoreFormat scoreFormat,
  required bool extended,
  required VoidCallback onPressed,
}) {
  if (loading) {
    return const FloatingActionButton(heroTag: 'anilist-detail-fab', onPressed: null, child: CircularProgressIndicator());
  }
  final status = entry?.status;
  final raw = entry?.scoreRaw ?? 0;
  final showScore = raw > 0 && status != 'COMPLETED';
  final isExtended = status != null && extended;
  final icon = Icon(switch (status) {
    'CURRENT' => Icons.play_arrow_rounded,
    'REPEATING' => Icons.replay_rounded,
    'COMPLETED' => Icons.check_rounded,
    'PLANNING' => Icons.bookmark_rounded,
    'PAUSED' => Icons.pause_rounded,
    'DROPPED' => Icons.close_rounded,
    _ => Icons.add_rounded,
  });
  final label = status == null ? S.current.Add_to_List : AnilistLabels.listStatus(status, anime: isAnime);
  return Builder(builder: (context) {
    final role = AppColors.of(context).statusOf(status);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: isExtended ? 1.0 : 0.0, end: isExtended ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) {
        final p = t.clamp(0.0, 1.0);
        return FloatingActionButton.extended(
          heroTag: 'anilist-detail-fab',
          tooltip: label,
          onPressed: onPressed,
          isExtended: true,
          extendedIconLabelSpacing: 0,
          extendedPadding: EdgeInsetsDirectional.only(start: 16, end: lerpDouble(16, 20, p)!),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(lerpDouble(28, 16, p)!)),
          icon: icon,
          label: ClipRect(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: p,
              child: Opacity(
                opacity: p,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (showScore) ...[
                      const SizedBox(width: 8),
                      AnilistUserScore(
                        raw: raw,
                        format: scoreFormat,
                        style: TextStyle(fontWeight: FontWeight.w700, color: role?.onContainer),
                      ),
                    ],
                  ]),
                ),
              ),
            ),
          ),
          backgroundColor: role?.container,
          foregroundColor: role?.onContainer,
        );
      },
    );
  });
}

/// The FAB animator without scale or rotation: the button only slides.
class AnilistNoScalingAnimation extends FloatingActionButtonAnimator {
  @override
  Offset getOffset({required Offset begin, required Offset end, required double progress}) =>
      Offset.lerp(begin, end, progress)!;

  @override
  Animation<double> getRotationAnimation({required Animation<double> parent}) => const AlwaysStoppedAnimation(1.0);

  @override
  Animation<double> getScaleAnimation({required Animation<double> parent}) => const AlwaysStoppedAnimation(1.0);
}

/// The title in the pinned app bar once the header has collapsed.
class AnilistCollapsedTitle extends StatelessWidget {
  final String title;

  const AnilistCollapsedTitle({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    final settings = context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final collapsed = settings != null && settings.currentExtent <= settings.minExtent + 12.0;
    return AnimatedOpacity(
      opacity: collapsed ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 180),
      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}
