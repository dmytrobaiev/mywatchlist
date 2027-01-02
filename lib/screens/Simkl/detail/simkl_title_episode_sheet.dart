import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show launchWebView;
import 'package:mywatchlist/widgets/Simkl/seasons/simkl_season_widgets.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/draggable_reading_sheet.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/common/media_cards.dart' show EpisodePicture;

/// What the sheet asks for an episode: its simkl.com page (null when it has none).
typedef SimklEpisodePageLoad = Future<SimklEpisodePage?> Function(SimklEpisode episode);

/// The episode sheet of a Simkl title (anime, or a show without TMDB seasons), in the look of
/// the TMDB episode sheet: close button and prev/next switcher, the picture, the title,
/// `date · runtime · rating · network`, the other titles, the synopsis, the reactions, and a
/// link to the page on simkl.com.
///
/// The API's episode shows at once; its simkl.com page ([load]) adds what the API lacks.
Future<void> showSimklTitleEpisodeSheet(
  BuildContext context, {
  required List<SimklEpisode> episodes,
  required int index,
  required SimklEpisodePageLoad load,
  required String Function(SimklEpisode episode) pageUrl,
  bool Function(SimklEpisode episode)? watched,
  String? fallbackUrl,
  DateTime Function()? now,
}) {
  return showDraggableReadingSheet<void>(
    context: context,
    heightFraction: 0.86,
    fitContent: true,
    builder: (_, controls) => SimklTitleEpisodeSheet(
      episodes: episodes,
      index: index,
      load: load,
      pageUrl: pageUrl,
      watched: watched,
      fallbackUrl: fallbackUrl,
      now: now,
      controls: controls,
    ),
  );
}

class SimklTitleEpisodeSheet extends StatefulWidget {
  final List<SimklEpisode> episodes;
  final int index;
  final SimklEpisodePageLoad load;
  final String Function(SimklEpisode episode) pageUrl;
  final bool Function(SimklEpisode episode)? watched;
  final String? fallbackUrl;
  final DateTime Function()? now;
  final ReadingSheetControls controls;

  const SimklTitleEpisodeSheet({
    super.key,
    required this.episodes,
    required this.index,
    required this.load,
    required this.pageUrl,
    required this.controls,
    this.watched,
    this.fallbackUrl,
    this.now,
  });

  @override
  State<SimklTitleEpisodeSheet> createState() => _SimklTitleEpisodeSheetState();
}

class _SimklTitleEpisodeSheetState extends State<SimklTitleEpisodeSheet> {
  late int _index = widget.index.clamp(0, widget.episodes.length - 1);
  final ScrollController _scroll = ScrollController();

  /// The page of each episode shown so far, asked once per episode while the sheet is open.
  final Map<int, Future<SimklEpisodePage?>> _pages = {};

  SimklEpisode get _current => widget.episodes[_index];

  Future<SimklEpisodePage?> _pageOf(int index) => _pages.putIfAbsent(index, () async {
        try {
          return await widget.load(widget.episodes[index]);
        } catch (_) {
          return null; // Offline or blocked: the sheet keeps the API's episode.
        }
      });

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

    Widget arrow(IconData icon, bool enabled, VoidCallback onTap) => InkWell(
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: 44,
            height: 40,
            child: Icon(icon, size: 22, color: enabled ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.3)),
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
                          arrow(Icons.chevron_left_rounded, canPrev, () => _step(-1)),
                          arrow(Icons.chevron_right_rounded, canNext, () => _step(1)),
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
                  key: ValueKey('simkl-title-ep-$_index'),
                  child: FutureBuilder<SimklEpisodePage?>(
                    future: _pageOf(_index),
                    builder: (context, snap) => _body(context, _current, snap.data, pillColor, isDark),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, SimklEpisode ep, SimklEpisodePage? page, Color pillColor, bool isDark) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final metaStyle = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, fontSize: 13.5);

    final number = ep.number;
    final apiTitle = ep.title.trim();
    // The API often titles an anime episode "Episode 5": the page has its real title.
    final generic = apiTitle.isEmpty || (number != null && apiTitle.toLowerCase() == 'episode $number');
    final name = (generic ? page?.title : null) ?? (apiTitle.isNotEmpty ? apiTitle : page?.title);
    final heading = number == null
        ? (name ?? s.Skd_Specials)
        : name == null
            ? s.Ep_Number(number)
            : '$number. $name';

    final date = ep.date == null ? (page?.aired ?? '') : simklSeasonDate(context, ep.date);
    final runtime = (ep.runtime != null && ep.runtime! > 0) ? ep.runtime : page?.runtime;
    final meta = [
      if (date.isNotEmpty) date,
      if (runtime != null && runtime > 0) s.Smp_Minutes(runtime),
      if (page?.rating != null) page!.rating!,
      if (page?.network != null) page!.network!,
    ].join(' · ');

    final now = (widget.now ?? DateTime.now)();
    final aired = ep.date == null ? ep.aired : !ep.date!.isAfter(now);
    final watched = widget.watched?.call(ep) ?? false;
    final picture = ep.imageUrl ?? page?.imageUrl;
    final synopsis = _nonEmpty(ep.description) ?? _nonEmpty(page?.description);
    final others = [
      for (final t in page?.otherTitles ?? const <String>[])
        if (t != name) t,
    ];
    final reactions = page?.reactions ?? const <SimklReaction>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (picture != null || widget.fallbackUrl != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: picture != null
                  ? GestureDetector(
                      onTap: () => zoomInImage(context, picture),
                      child: AppImage(url: picture, fit: BoxFit.cover, placeholderColor: scheme.surfaceContainerHighest),
                    )
                  : EpisodePicture(
                      url: null,
                      fallbackUrl: widget.fallbackUrl,
                      number: number ?? 0,
                      width: double.infinity,
                      height: double.infinity,
                    ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          heading,
          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 20, height: 1.25),
        ),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            others.join(' · '),
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, fontStyle: FontStyle.italic),
          ),
        ],
        if (meta.isNotEmpty || !aired || ep.isSpecial || watched) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (meta.isNotEmpty) Text(meta, style: metaStyle),
              if (!aired) SimklEpisodeTag(s.Smp_Not_Aired, colors.warning),
              if (ep.isSpecial) SimklEpisodeTag(s.Skd_Specials, colors.warning),
              if (watched) SimklEpisodeTag(s.Sks_Watched, colors.success),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Text(s.Ep_Synopsis, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500, fontSize: 15.5)),
        const SizedBox(height: 8),
        Text(
          synopsis ?? s.Ep_No_Synopsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 14.5,
            height: 1.48,
            color: synopsis == null ? scheme.onSurfaceVariant : scheme.onSurface.withValues(alpha: 0.92),
          ),
        ),
        if (reactions.isNotEmpty && page!.reactionCount > 0) ...[
          const SizedBox(height: 18),
          Text(s.Sep_Reactions,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500, fontSize: 15.5)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final r in reactions) _reaction(context, r)]),
        ],
        const SizedBox(height: 18),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _pill(context, pillColor, isDark, s.Sk_Open_On_Simkl, widget.pageUrl(ep)),
        ]),
      ],
    );
  }

  static String? _nonEmpty(String? s) => s == null || s.trim().isEmpty ? null : s.trim();

  static String _reactionName(SimklReaction r) {
    final s = S.current;
    return switch (r.name.toLowerCase()) {
      'upvote' => s.Sep_Reaction_Upvote,
      'funny' => s.Sep_Reaction_Funny,
      'love' => s.Sep_Reaction_Love,
      'surprised' => s.Sep_Reaction_Surprised,
      'angry' => s.Sep_Reaction_Angry,
      'sad' => s.Sep_Reaction_Sad,
      _ => r.name,
    };
  }

  Widget _reaction(BuildContext context, SimklReaction r) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = r.count > 0;
    return Opacity(
      opacity: active ? 1 : 0.45,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 22,
            height: 22,
            child: AppImage(url: r.emojiUrl, fit: BoxFit.contain, placeholderColor: Colors.transparent),
          ),
          const SizedBox(width: 6),
          Text('${r.count}', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(width: 4),
          Text(_reactionName(r), style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
        ]),
      ),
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
        onTap: () => launchWebView(url, context: context),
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
