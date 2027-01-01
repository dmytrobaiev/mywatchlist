import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_format.dart';
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_units_sections.dart' show kitsuUnitUpcoming;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/draggable_reading_sheet.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';

/// The episode (or chapter) sheet of a Kitsu title, native and in the look of the AniList and
/// Simkl sheets: close button and prev/next switcher, the picture (Kitsu's thumbnail, else the
/// cover), the number and title, `date · length`, the countdown of one still to come, Kitsu's
/// synopsis, then the episode's discussion, "Watched up to here" (in the library only; it sets
/// the progress, going back asks first) and the episode on kitsu.app. Everything comes from the
/// page already read: the sheet asks for nothing.
Future<void> showKitsuEpisodeSheet(
  BuildContext context, {
  required KitsuMediaKind kind,
  required List<KitsuUnit> units,
  required int index,
  required void Function(KitsuUnit unit) onDiscussion,
  required void Function(String url) onOpenUrl,
  String? Function(KitsuUnit unit)? pageUrl,
  String? fallbackUrl,
  bool Function(KitsuUnit unit)? watched,
  Future<void> Function(KitsuUnit unit)? onWatchedUpTo,
  DateTime Function()? now,
}) {
  return showDraggableReadingSheet<void>(
    context: context,
    heightFraction: 0.86,
    fitContent: true,
    builder: (_, controls) => KitsuEpisodeSheet(
      kind: kind,
      units: units,
      index: index,
      onDiscussion: onDiscussion,
      onOpenUrl: onOpenUrl,
      pageUrl: pageUrl,
      fallbackUrl: fallbackUrl,
      watched: watched,
      onWatchedUpTo: onWatchedUpTo,
      now: now,
      controls: controls,
    ),
  );
}

class KitsuEpisodeSheet extends StatefulWidget {
  final KitsuMediaKind kind;
  final List<KitsuUnit> units;
  final int index;
  final void Function(KitsuUnit unit) onDiscussion;
  final void Function(String url) onOpenUrl;
  final String? Function(KitsuUnit unit)? pageUrl;
  final String? fallbackUrl;
  final bool Function(KitsuUnit unit)? watched;
  final Future<void> Function(KitsuUnit unit)? onWatchedUpTo;
  final DateTime Function()? now;
  final ReadingSheetControls controls;

  const KitsuEpisodeSheet({
    super.key,
    required this.kind,
    required this.units,
    required this.index,
    required this.onDiscussion,
    required this.onOpenUrl,
    required this.controls,
    this.pageUrl,
    this.fallbackUrl,
    this.watched,
    this.onWatchedUpTo,
    this.now,
  });

  @override
  State<KitsuEpisodeSheet> createState() => _KitsuEpisodeSheetState();
}

class _KitsuEpisodeSheetState extends State<KitsuEpisodeSheet> {
  late int _index = widget.index.clamp(0, widget.units.length - 1);
  final ScrollController _scroll = ScrollController();
  bool _busy = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _step(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= widget.units.length) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _index = next);
  }

  Future<void> _watchedUpTo(KitsuUnit unit) async {
    final write = widget.onWatchedUpTo;
    if (write == null || _busy) return;
    setState(() => _busy = true);
    try {
      await write(unit);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final pillColor = isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest;
    final canPrev = _index > 0;
    final canNext = _index < widget.units.length - 1;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final s = S.current;
    final anime = widget.kind == KitsuMediaKind.anime;

    Widget arrow(IconData icon, bool enabled, String tip, VoidCallback onTap) => Tooltip(
          message: tip,
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: SizedBox(
              width: 44,
              height: 40,
              child: Icon(icon, size: 22, color: enabled ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.3)),
            ),
          ),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReadingSheetDragHeader(
          controls: widget.controls,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Row(
                  children: [
                    Material(
                      color: pillColor,
                      elevation: isDark ? 0 : 1.5,
                      shadowColor: Colors.black26,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: widget.controls.dismiss,
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(Icons.close_rounded, size: 20, color: scheme.onSurface),
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (widget.units.length > 1)
                      Material(
                        color: pillColor,
                        elevation: isDark ? 0 : 1.5,
                        shadowColor: Colors.black26,
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          arrow(Icons.chevron_left_rounded, canPrev, anime ? s.Alt_Previous_Episode : s.Kti_Previous_Chapter,
                              () => _step(-1)),
                          arrow(Icons.chevron_right_rounded, canNext, anime ? s.Alt_Next_Episode : s.Kti_Next_Chapter,
                              () => _step(1)),
                        ]),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: SingleChildScrollView(
              controller: _scroll,
              physics: widget.controls.bodyScrollPhysics,
              padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + bottomInset),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                layoutBuilder: (currentChild, previousChildren) => Stack(
                  alignment: Alignment.topLeft,
                  children: [...previousChildren, if (currentChild != null) currentChild],
                ),
                child: KeyedSubtree(
                  key: ValueKey('kitsu-unit-$_index'),
                  child: _body(context, widget.units[_index], pillColor, isDark),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, KitsuUnit unit, Color pillColor, bool isDark) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final metaStyle = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, fontSize: 13.5);
    final now = (widget.now ?? DateTime.now)();
    final anime = widget.kind == KitsuMediaKind.anime;
    final upcoming = kitsuUnitUpcoming(unit, now);
    final at = unit.releasedAt;
    final length = KitsuDetailFormat.length(unit.length);
    final meta = [
      if (at != null) KitsuDetailFormat.day(at),
      if (length != null) length,
    ].join(' · ');
    final countdown = at == null || !upcoming ? null : KitsuDetailFormat.countdown(at, now: now);
    final watched = widget.watched?.call(unit) ?? false;
    final picture = unit.thumbnail?.url;
    final fallback = widget.fallbackUrl;
    final url = widget.pageUrl?.call(unit);
    final synopsis = unit.description?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (picture != null || fallback != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: picture != null
                  ? GestureDetector(
                      onTap: () => zoomInImage(context, picture),
                      child: AppImage(url: picture, fit: BoxFit.cover, placeholderColor: scheme.surfaceContainerHighest),
                    )
                  : Stack(fit: StackFit.expand, children: [
                      AppImage(url: fallback, fit: BoxFit.cover, placeholderColor: scheme.surfaceContainerHighest),
                      ColoredBox(color: Colors.black.withValues(alpha: .45)),
                      Center(
                        child: Text('${unit.number}',
                            style: theme.textTheme.displaySmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                      ),
                    ]),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          KitsuDetailFormat.unitHeading(widget.kind, unit),
          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 20, height: 1.25),
        ),
        if (meta.isNotEmpty || upcoming || watched) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (meta.isNotEmpty) Text(meta, style: metaStyle),
              if (upcoming) _Tag(countdown == null ? s.Smp_Not_Aired : s.Alt_Airs_In(countdown), colors.warning),
              if (watched) _Tag(anime ? s.Kr_Watched : s.Kti_Read, colors.success),
            ],
          ),
        ],
        if (synopsis.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(synopsis, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
        ],
        const SizedBox(height: 18),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _pill(context, pillColor, isDark, Icons.forum_outlined, s.Kr_Discussion, () => widget.onDiscussion(unit)),
          if (widget.onWatchedUpTo != null && !watched && !upcoming)
            _pill(
              context,
              pillColor,
              isDark,
              Icons.check_rounded,
              anime ? s.Kr_Watched_Up_To : s.Kr_Read_Up_To,
              _busy ? null : () => _watchedUpTo(unit),
              key: const ValueKey('kitsu-unit-watched-up-to'),
            ),
          if (url != null)
            _pill(context, pillColor, isDark, Icons.open_in_new_rounded, s.Kmp_Open_On_Kitsu, () => widget.onOpenUrl(url)),
        ]),
      ],
    );
  }

  Widget _pill(BuildContext context, Color color, bool isDark, IconData icon, String label, VoidCallback? onTap,
      {Key? key}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      key: key,
      color: color,
      elevation: isDark ? 0 : 1.5,
      shadowColor: Colors.black26,
      shape: StadiumBorder(
        side: isDark ? BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.3)) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: scheme.onSurface),
            const SizedBox(width: 8),
            Text(label,
                style: theme.textTheme.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: scheme.onSurface)),
          ]),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String label;
  final AppColorRole role;

  const _Tag(this.label, this.role);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: role.container, borderRadius: BorderRadius.circular(6)),
        child: Text(label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: role.onContainer, fontWeight: FontWeight.bold)),
      );
}
