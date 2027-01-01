import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/person/simkl_person_routes.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_season_watch.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_models.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_season.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show launchWebView;
import 'package:mywatchlist/widgets/Simkl/person/simkl_person_widgets.dart' show SimklCastPicture;
import 'package:mywatchlist/widgets/Simkl/seasons/simkl_season_widgets.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/draggable_reading_sheet.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/common/media_cards.dart' show EpisodePicture;

/// The episode sheet of a TMDB season, in the look of MAL's episode sheet: close button and
/// prev/next switcher, the 16:9 still, the title, `date · runtime · ★ score`, the overview,
/// the watched button (shows on the list), directors and writers, guest stars, the crew count,
/// and links to TMDB and IMDb.
Future<void> showSimklEpisodeSheet(
  BuildContext context, {
  required int tmdbTvId,
  required List<SimklTmdbEpisode> episodes,
  required int index,
  String? imdbId,
  String? fallbackUrl,
  SimklSeasonWatch? watch,
}) {
  return showDraggableReadingSheet<void>(
    context: context,
    heightFraction: 0.86,
    fitContent: true,
    builder: (_, controls) => SimklEpisodeSheet(
      tmdbTvId: tmdbTvId,
      episodes: episodes,
      index: index,
      imdbId: imdbId,
      fallbackUrl: fallbackUrl,
      watch: watch,
      controls: controls,
    ),
  );
}

class SimklEpisodeSheet extends StatefulWidget {
  final int tmdbTvId;
  final List<SimklTmdbEpisode> episodes;
  final int index;
  final String? imdbId;
  final String? fallbackUrl;
  final SimklSeasonWatch? watch;
  final ReadingSheetControls controls;

  const SimklEpisodeSheet({
    super.key,
    required this.tmdbTvId,
    required this.episodes,
    required this.index,
    required this.controls,
    this.imdbId,
    this.fallbackUrl,
    this.watch,
  });

  @override
  State<SimklEpisodeSheet> createState() => _SimklEpisodeSheetState();
}

class _SimklEpisodeSheetState extends State<SimklEpisodeSheet> {
  late int _index = widget.index.clamp(0, widget.episodes.length - 1);
  final ScrollController _scroll = ScrollController();

  SimklTmdbEpisode get _current => widget.episodes[_index];

  @override
  void initState() {
    super.initState();
    widget.watch?.addListener(_changed);
  }

  @override
  void dispose() {
    widget.watch?.removeListener(_changed);
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _step(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= widget.episodes.length) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _index = next);
  }

  Future<void> _toggle(SimklTmdbEpisode ep) async {
    final watch = widget.watch;
    if (watch == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await watch.toggle(ep.season, ep.number);
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(S.current.Sk_Edit_Failed)));
    }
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
                  key: ValueKey('simkl-ep-${_current.season}-${_current.number}'),
                  child: _body(context, _current, pillColor, isDark),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, SimklTmdbEpisode ep, Color pillColor, bool isDark) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final watch = widget.watch;
    final metaStyle = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, fontSize: 13.5);
    final date = simklSeasonDate(context, ep.airDate);
    final pieces = <InlineSpan>[
      if (date.isNotEmpty) TextSpan(text: date),
      if (ep.runtime != null && ep.runtime! > 0) TextSpan(text: s.Smp_Minutes(ep.runtime!)),
      if (ep.voteAverage != null)
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.star_rounded, size: 15, color: scheme.onSurfaceVariant),
            const SizedBox(width: 2),
            Text(ep.voteAverage!.toStringAsFixed(1), style: metaStyle),
          ]),
        ),
    ];
    final meta = <InlineSpan>[];
    for (var i = 0; i < pieces.length; i++) {
      if (i > 0) meta.add(const TextSpan(text: ' · '));
      meta.add(pieces[i]);
    }
    final title = ep.name.isNotEmpty ? ep.name : s.Ep_Number(ep.number);
    final aired = ep.airedBy(DateTime.now());
    final watched = watch?.isWatched(ep.season, ep.number) ?? false;
    final canMark = aired && (watch?.canMark(ep.season, ep.number) ?? false);
    final still = ep.stillLargeUrl;
    final directors = ep.directors;
    final writers = ep.writers;
    final imdb = widget.imdbId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (still != null || widget.fallbackUrl != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: still != null
                  ? GestureDetector(
                      onTap: () => zoomInImage(context, SimklTmdbImages.original(ep.stillPath) ?? still),
                      child: AppImage(url: still, fit: BoxFit.cover, placeholderColor: scheme.surfaceContainerHighest),
                    )
                  : EpisodePicture(
                      url: null,
                      fallbackUrl: widget.fallbackUrl,
                      number: ep.number,
                      width: double.infinity,
                      height: double.infinity,
                    ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          '${ep.number}. $title',
          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 20, height: 1.25),
        ),
        if (meta.isNotEmpty || !aired || ep.isFinale || watched) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (meta.isNotEmpty) Text.rich(TextSpan(style: metaStyle, children: meta)),
              if (!aired) SimklEpisodeTag(s.Smp_Not_Aired, colors.warning),
              if (ep.isFinale) SimklEpisodeTag(s.Sks_Finale, colors.warning),
              if (watched) SimklEpisodeTag(s.Sks_Watched, colors.success),
            ],
          ),
        ],
        if (canMark) ...[
          const SizedBox(height: 14),
          watched
              ? OutlinedButton.icon(
                  onPressed: watch!.busy ? null : () => _toggle(ep),
                  icon: const Icon(Icons.remove_done_rounded, size: 18),
                  label: Text(s.Sks_Mark_Unwatched),
                )
              : FilledButton.tonalIcon(
                  onPressed: watch!.busy ? null : () => _toggle(ep),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(s.Sks_Mark_Watched),
                ),
        ],
        const SizedBox(height: 18),
        Text(s.Ep_Synopsis, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500, fontSize: 15.5)),
        const SizedBox(height: 8),
        Text(
          ep.overview ?? s.Ep_No_Synopsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 14.5,
            height: 1.48,
            color: ep.overview == null ? scheme.onSurfaceVariant : scheme.onSurface.withValues(alpha: 0.92),
          ),
        ),
        if (directors.isNotEmpty) _people(context, s.Sks_Directed_By, directors),
        if (writers.isNotEmpty) _people(context, s.Sks_Written_By, writers),
        if (ep.guestStars.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(s.Sks_Guest_Stars,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500, fontSize: 15.5)),
          const SizedBox(height: 8),
          SizedBox(
            height: 150,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: ep.guestStars.length,
              separatorBuilder: (a, b) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final g = ep.guestStars[i];
                return SizedBox(
                  width: 72,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => openSimklPerson(context, g.id, name: g.name),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SimklCastPicture(url: g.profileUrl, width: 72, height: 96, semanticLabel: g.name),
                      const SizedBox(height: 4),
                      Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium),
                      if (g.character.isNotEmpty)
                        Text(g.character,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                    ]),
                  ),
                );
              },
            ),
          ),
        ],
        if (ep.crew.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(s.Sks_Crew_Count(ep.crew.length), style: metaStyle),
        ],
        const SizedBox(height: 18),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _pill(context, pillColor, isDark, s.Sks_Open_Tmdb, ep.tmdbUrl(widget.tmdbTvId)),
          if (imdb != null)
            _pill(context, pillColor, isDark, s.Sks_Open_Imdb,
                'https://www.imdb.com/title/$imdb/episodes/?season=${ep.season}'),
        ]),
      ],
    );
  }

  Widget _people(BuildContext context, String label, List<SimklTmdbCrewMember> people) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 110,
          child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
        ),
        Expanded(
          child: Wrap(spacing: 4, runSpacing: 2, children: [
            for (var i = 0; i < people.length; i++)
              InkWell(
                onTap: () => openSimklPerson(context, people[i].id, name: people[i].name),
                child: Text('${people[i].name}${i < people.length - 1 ? ',' : ''}',
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.primary)),
              ),
          ]),
        ),
      ]),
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
