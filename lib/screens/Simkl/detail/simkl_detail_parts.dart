import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_sections.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_section_prefs.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/custombutton.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Title row (name, trailing widget, "view all" arrow) above a section body; the first section
/// has none (the MAL page's frame).
class SimklSectionFrame extends StatelessWidget {
  final SimklDetailSection section;
  final bool isFirst;

  const SimklSectionFrame({super.key, required this.section, required this.isFirst});

  static const double _pad = simklDetailPadding;

  @override
  Widget build(BuildContext context) {
    final onViewAll = section.onViewAll;
    final trailing = section.trailing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isFirst && !section.skipTitle)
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

/// Opens the "Customize sections" sheet of the Simkl title page: reorder with the handle, show
/// or hide with the switch. Each change is saved at once in Simkl's own preference, which the
/// open page follows.
Future<void> showSimklSectionsCustomizer(BuildContext context, {SimklSectionPrefs? prefs}) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SimklSectionsCustomizer(prefs: prefs ?? SimklSectionPrefs.instance),
    );

class SimklSectionsCustomizer extends StatefulWidget {
  final SimklSectionPrefs prefs;

  const SimklSectionsCustomizer({super.key, required this.prefs});

  @override
  State<SimklSectionsCustomizer> createState() => _SimklSectionsCustomizerState();
}

class _SimklSectionsCustomizerState extends State<SimklSectionsCustomizer> {
  late List<SimklSectionPref> _items = List.of(widget.prefs.sections.value);

  void _save(List<SimklSectionPref> items) {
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
                TextButton(onPressed: () => _save(List.of(SimklSectionPrefs.defaults)), child: Text(s.Dh_Customize_Reset)),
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
                  title: Text(simklSectionLabel(item.type)),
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

/// The list button of the page (the MAL page's FAB): spinner while the record loads, the
/// status with its icon and the user's score, shrinking to the icon once scrolled. Null when
/// the record failed or the user is signed out.
Widget? buildSimklDetailFab({
  required bool loading,
  required bool available,
  required ListEntryView? entry,
  required bool extended,
  required VoidCallback onPressed,
}) {
  if (loading) return FloatingActionButton(onPressed: null, child: const CircularProgressIndicator());
  if (!available) return null;
  final status = entry?.status;
  final score = entry?.score ?? 0;
  final showScore = score > 0 && status != ListEntryStatus.completed;
  final isExtended = status != null && extended;
  final icon = Icon(switch (status) {
    ListEntryStatus.current => Icons.play_arrow_rounded,
    ListEntryStatus.completed => Icons.check_rounded,
    ListEntryStatus.planned => Icons.bookmark_rounded,
    ListEntryStatus.onHold => Icons.pause_rounded,
    ListEntryStatus.dropped => Icons.close_rounded,
    null => Icons.add_rounded,
  });
  final label = status?.label(isAnime: true) ?? S.current.Add_to_List;
  return Builder(builder: (context) {
    final role = status == null ? null : AppColors.of(context).statusOf(status.malValue(isAnime: true));
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: isExtended ? 1.0 : 0.0, end: isExtended ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) {
        final p = t.clamp(0.0, 1.0);
        return FloatingActionButton.extended(
          heroTag: 'simkl-detail-fab',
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
                      const SizedBox(width: 6),
                      const Icon(Icons.star_rounded, size: 18),
                      const SizedBox(width: 2),
                      Text('$score', style: const TextStyle(fontWeight: FontWeight.w700)),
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
class SimklNoScalingAnimation extends FloatingActionButtonAnimator {
  @override
  Offset getOffset({required Offset begin, required Offset end, required double progress}) =>
      Offset.lerp(begin, end, progress)!;

  @override
  Animation<double> getRotationAnimation({required Animation<double> parent}) => const AlwaysStoppedAnimation(1.0);

  @override
  Animation<double> getScaleAnimation({required Animation<double> parent}) => const AlwaysStoppedAnimation(1.0);
}

/// The title in the pinned app bar once the header has collapsed.
class SimklCollapsedTitle extends StatelessWidget {
  final String title;

  const SimklCollapsedTitle({super.key, required this.title});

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
