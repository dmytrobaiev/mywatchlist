import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_episodes_section.dart' show anilistEpisodeDate;
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_format.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/draggable_reading_sheet.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';

/// The episode sheet of an AniList title, native and in the look of the Simkl sheets: close
/// button and prev/next switcher, the picture (the official thumbnail, else the banner), the
/// title, `date · runtime · site`, the countdown of an episode to come, and the links to the
/// streaming site and to the title on anilist.co. Everything comes from the page already
/// read: the sheet asks for nothing.
Future<void> showAnilistEpisodeSheet(
  BuildContext context, {
  required List<AnilistEpisode> episodes,
  required int index,
  required void Function(String url) onOpenUrl,
  String? pageUrl,
  String? fallbackUrl,
  int? minutes,
  bool Function(AnilistEpisode episode)? watched,
  DateTime Function()? now,
}) {
  return showDraggableReadingSheet<void>(
    context: context,
    heightFraction: 0.86,
    fitContent: true,
    builder: (_, controls) => AnilistEpisodeSheet(
      episodes: episodes,
      index: index,
      onOpenUrl: onOpenUrl,
      pageUrl: pageUrl,
      fallbackUrl: fallbackUrl,
      minutes: minutes,
      watched: watched,
      now: now,
      controls: controls,
    ),
  );
}

class AnilistEpisodeSheet extends StatefulWidget {
  final List<AnilistEpisode> episodes;
  final int index;
  final void Function(String url) onOpenUrl;
  final String? pageUrl;
  final String? fallbackUrl;
  final int? minutes;
  final bool Function(AnilistEpisode episode)? watched;
  final DateTime Function()? now;
  final ReadingSheetControls controls;

  const AnilistEpisodeSheet({
    super.key,
    required this.episodes,
    required this.index,
    required this.onOpenUrl,
    required this.controls,
    this.pageUrl,
    this.fallbackUrl,
    this.minutes,
    this.watched,
    this.now,
  });

  @override
  State<AnilistEpisodeSheet> createState() => _AnilistEpisodeSheetState();
}

class _AnilistEpisodeSheetState extends State<AnilistEpisodeSheet> {
  late int _index = widget.index.clamp(0, widget.episodes.length - 1);
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _step(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= widget.episodes.length) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _index = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final pillColor = isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest;
    final canPrev = _index > 0;
    final canNext = _index < widget.episodes.length - 1;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final s = S.current;

    Widget arrow(IconData icon, bool enabled, String tip, VoidCallback onTap) => Tooltip(
          message: tip,
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: SizedBox(
              width: 44,
              height: 40,
              child:
                  Icon(icon, size: 22, color: enabled ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.3)),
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
                    if (widget.episodes.length > 1)
                      Material(
                        color: pillColor,
                        elevation: isDark ? 0 : 1.5,
                        shadowColor: Colors.black26,
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          arrow(Icons.chevron_left_rounded, canPrev, s.Alt_Previous_Episode, () => _step(-1)),
                          arrow(Icons.chevron_right_rounded, canNext, s.Alt_Next_Episode, () => _step(1)),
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
                  key: ValueKey('anilist-ep-$_index'),
                  child: _body(context, widget.episodes[_index], pillColor, isDark),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, AnilistEpisode ep, Color pillColor, bool isDark) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final metaStyle = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, fontSize: 13.5);
    final now = (widget.now ?? DateTime.now)();
    final number = ep.number;
    final heading = number == null
        ? (ep.title ?? '')
        : ep.title == null
            ? s.Ep_Number(number)
            : '$number. ${ep.title}';
    final aired = ep.airedAt(now);
    final at = ep.airingAt;
    final minutes = widget.minutes;
    final meta = [
      if (at != null) anilistEpisodeDate(at, withTime: !aired),
      if (minutes != null && minutes > 0) s.Smp_Minutes(minutes),
      if (ep.site != null) ep.site!,
    ].join(' · ');
    final countdown = at == null || aired ? null : AnilistMediaFormat.countdown(at, now: now);
    final watched = widget.watched?.call(ep) ?? false;
    final picture = ep.thumbnail;
    final fallback = widget.fallbackUrl;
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
                      if (number != null)
                        Center(
                          child: Text('$number',
                              style: theme.textTheme.displaySmall
                                  ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                        ),
                    ]),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          heading,
          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 20, height: 1.25),
        ),
        if (meta.isNotEmpty || !aired || watched) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (meta.isNotEmpty) Text(meta, style: metaStyle),
              if (!aired) _Tag(countdown == null ? s.Smp_Not_Aired : s.Alt_Airs_In(countdown), colors.warning),
              if (watched) _Tag(s.Sks_Watched, colors.success),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (ep.url != null) _pill(context, pillColor, isDark, s.Alt_Watch_On(ep.site ?? s.Amp_Links), ep.url!),
          if (widget.pageUrl != null) _pill(context, pillColor, isDark, s.Amp_Open_Anilist, widget.pageUrl!),
        ]),
      ],
    );
  }

  Widget _pill(BuildContext context, Color color, bool isDark, String label, String url) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: color,
      elevation: isDark ? 0 : 1.5,
      shadowColor: Colors.black26,
      shape: StadiumBorder(
        side: isDark ? BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.3)) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => widget.onOpenUrl(url),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.open_in_new_rounded, size: 18, color: scheme.onSurface),
            const SizedBox(width: 8),
            Text(label,
                style: theme.textTheme.labelLarge
                    ?.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: scheme.onSurface)),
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
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: role.onContainer, fontWeight: FontWeight.bold)),
      );
}
