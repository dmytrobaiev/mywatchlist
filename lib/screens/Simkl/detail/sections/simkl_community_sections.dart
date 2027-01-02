import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_info_sections.dart' show simklDay;
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_host.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_sections.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';
import 'package:mywatchlist/widgets/Simkl/detail/simkl_detail_widgets.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_sections.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';

/// A TMDB review in the card of simkl.com's reviews (its 0-10 rating as the overall score).
SimklReview simklReviewOfTmdb(SimklTmdbReview r) => SimklReview(
      author: r.author,
      avatarUrl: r.avatarUrl,
      date: r.createdAt == null ? null : simklDay(r.createdAt!.toLocal()),
      url: r.url,
      overall: r.rating?.round(),
      text: r.content,
      truncated: r.content.length > 600,
    );

/// Every review of the strip: simkl.com's first ones, then TMDB's.
List<SimklReview> simklReviews(SimklDetailData data) => [
      ...?data.page?.reviews?.items,
      for (final r in data.tmdb?.reviews ?? const <SimklTmdbReview>[]) simklReviewOfTmdb(r),
    ];

/// Reviews: simkl.com's summary and reviews, then TMDB's; the arrow opens every review.
SimklDetailSection? simklReviewsSection(SimklDetailData data, SimklDetailHost host) {
  final items = simklReviews(data);
  if (items.isEmpty) return null;
  final summary = data.page?.reviews?.summary;
  return SimklDetailSection(
    SimklSectionType.reviews,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (summary != null) SimklReviewSummaryRow(summary),
        SimklStrip(
          height: 300,
          itemCount: items.length,
          itemBuilder: (context, i) => SimklReviewCard(
            review: items[i],
            onOpen: items[i].url != null && i >= (data.page?.reviews?.items.length ?? 0)
                ? () => host.openUrl(items[i].url!)
                : host.openReviews,
          ),
        ),
      ],
    ),
    onViewAll: (_) => host.openReviews(),
  );
}

/// Forums: simkl.com's comments and memos, loaded when the section comes near the screen.
SimklDetailSection? simklForumsSection(SimklDetailData data, SimklDetailHost host) {
  final counters = data.page?.counters;
  final comments = (counters?.comments ?? 0) > 0;
  final memos = (counters?.memos ?? 0) > 0;
  if (!comments && !memos) return null;
  final slug = data.title?.slug ?? data.slug;
  return SimklDetailSection(
    SimklSectionType.forums,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (comments)
          SimklLazyLoad<List<SimklComment>>(
            key: ValueKey(('comments', host.forumsGeneration)),
            initial: () => host.service.peek<List<SimklComment>>(SimklDetailService.commentsKey(data.simklId, data.kind)),
            load: () => host.service.comments(data.simklId, slug, kind: data.kind),
            builder: (context, items, done) {
              if (!done) return const SimklBlockSkeleton(height: 120);
              if (items == null || items.isEmpty) return const SizedBox.shrink();
              return _ForumBlock(
                title: S.current.Smp_Comments_Count(counters!.comments!, SimklFormat.count(counters.comments!)),
                onViewAll: host.openComments,
                children: [for (final c in items.take(3)) SimklCommentTile(c)],
              );
            },
          ),
        if (memos)
          SimklLazyLoad<List<SimklMemo>>(
            key: ValueKey(('memos', host.forumsGeneration)),
            initial: () => host.service.peek<List<SimklMemo>>(SimklDetailService.memosKey(data.simklId, data.kind)),
            load: () => host.service.memos(data.simklId, slug, kind: data.kind),
            builder: (context, items, done) {
              if (!done) return const SimklBlockSkeleton(height: 120);
              if (items == null || items.isEmpty) return const SizedBox.shrink();
              final top = [...items]..sort((a, b) => b.likes.compareTo(a.likes));
              return _ForumBlock(
                title: S.current.Smp_Memos_Count(counters!.memos!, SimklFormat.count(counters.memos!)),
                onViewAll: host.openMemos,
                children: [for (final m in top.take(5)) SimklMemoTile(m)],
              );
            },
          ),
      ],
    ),
    onViewAll: (_) => comments ? host.openComments() : host.openMemos(),
  );
}

class _ForumBlock extends StatelessWidget {
  final String title;
  final VoidCallback onViewAll;
  final List<Widget> children;

  const _ForumBlock({required this.title, required this.onViewAll, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(simklDetailPadding + 10, 4, simklDetailPadding, 4),
          child: Row(children: [
            Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
            TextButton(onPressed: onViewAll, child: Text(S.current.Smp_View_All)),
          ]),
        ),
        ...children,
      ],
    );
  }
}

/// Stats: simkl.com's watchers by list status as the MAL page's bars, the community counters
/// and the drop rate.
SimklDetailSection? simklStatsSection(SimklDetailData data, SimklDetailHost host) {
  final watchers = data.page?.watchers;
  final counters = data.page?.counters;
  final drop = data.title?.dropRate;
  final counterRow = <SimklCounter>[
    if ((counters?.reactions ?? 0) > 0)
      SimklCounter(Icons.emoji_emotions_outlined,
          S.current.Smp_Reactions_Count(counters!.reactions!, SimklFormat.count(counters.reactions!)),
          () => host.openUrl(data.pageUrl)),
    if ((counters?.reviews ?? 0) > 0)
      SimklCounter(Icons.rate_review_outlined,
          S.current.Smp_Reviews_Count(counters!.reviews!, SimklFormat.count(counters.reviews!)), host.openReviews),
    if ((counters?.comments ?? 0) > 0)
      SimklCounter(Icons.forum_outlined,
          S.current.Smp_Comments_Count(counters!.comments!, SimklFormat.count(counters.comments!)), host.openComments),
    if ((counters?.memos ?? 0) > 0)
      SimklCounter(Icons.sticky_note_2_outlined,
          S.current.Smp_Memos_Count(counters!.memos!, SimklFormat.count(counters.memos!)), host.openMemos),
  ];
  final hasWatchers = watchers != null && (watchers.total ?? watchers.sum) > 0;
  if (!hasWatchers && counterRow.isEmpty) return null;
  return SimklDetailSection(
    SimklSectionType.stats,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasWatchers) SimklWatcherBars(watchers: watchers, dropRate: drop),
        if (counterRow.isNotEmpty) ...[
          const SizedBox(height: 12),
          SimklCountersRow(counterRow),
        ],
      ],
    ),
  );
}

/// The MAL page's list-status bars, from simkl.com's watchers.
class SimklWatcherBars extends StatelessWidget {
  final SimklWatchers watchers;
  final double? dropRate;
  static const double _maxBar = 150;

  const SimklWatcherBars({super.key, required this.watchers, this.dropRate});

  static ListStatusTone _tone(SimklWatcherStatus s) => switch (s) {
        SimklWatcherStatus.watching => ListStatusTone.watching,
        SimklWatcherStatus.planToWatch => ListStatusTone.planned,
        SimklWatcherStatus.completed => ListStatusTone.completed,
        SimklWatcherStatus.onHold => ListStatusTone.onHold,
        SimklWatcherStatus.dropped => ListStatusTone.dropped,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final locale = Localizations.localeOf(context).toString();
    final compact = NumberFormat.compact(locale: locale);
    final total = (watchers.total ?? watchers.sum).toDouble();
    final buckets = watchers.buckets;
    final maxValue = buckets.fold<double>(1, (m, b) => b.users > m ? b.users.toDouble() : m);
    final small = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          SizedBox(
            height: _maxBar + 90,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final b in buckets)
                  Expanded(
                    child: Semantics(
                      label: '${SimklFormat.watcherStatus(b.status)}: ${compact.format(b.users)}',
                      excludeSemantics: true,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              SimklFormat.percent(b.percent ?? (total > 0 ? b.users * 100 / total : 0)),
                              style: small,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            height: (b.users / maxValue * _maxBar).clamp(2.0, _maxBar),
                            width: 22,
                            decoration: BoxDecoration(
                              color: colors.status(_tone(b.status)).color,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                            ),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 30,
                            child: Text(SimklFormat.watcherStatus(b.status),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall),
                          ),
                          Text(compact.format(b.users), style: theme.textTheme.labelMedium),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            [
              '${S.current.Smp_Total} ${SimklFormat.count(total.round())}',
              if (dropRate != null) '${S.current.Smp_Drop_Rate} ${SimklFormat.percent(dropRate!)}',
            ].join(' · '),
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// A service that rates the title in the Score stats section.
enum SimklScoreService { simkl, imdb, mal, tmdb }

/// One rating source of the Score stats section.
@immutable
class SimklScoreSource {
  final SimklScoreService service;
  final double rating;
  final int? votes;

  const SimklScoreSource(this.service, this.rating, this.votes);

  String get name => switch (service) {
        SimklScoreService.simkl => 'Simkl',
        SimklScoreService.imdb => S.current.Smp_Imdb,
        SimklScoreService.mal => S.current.Smp_Mal,
        SimklScoreService.tmdb => 'TMDB',
      };
}

/// The ratings of the title: Simkl's, IMDb's and MyAnimeList's (as Simkl gives them), TMDB's.
List<SimklScoreSource> simklScoreSources(SimklDetailData data) {
  final t = data.title;
  final tm = data.tmdb;
  return [
    if (t?.simklRating case final r?) SimklScoreSource(SimklScoreService.simkl, r.rating, r.votes),
    if (t?.imdbRating case final r?) SimklScoreSource(SimklScoreService.imdb, r.rating, r.votes),
    if (t?.malRating case final r?) SimklScoreSource(SimklScoreService.mal, r.rating, r.votes),
    if (tm != null && (tm.voteAverage ?? 0) > 0 && tm.voteCount > 0)
      SimklScoreSource(SimklScoreService.tmdb, tm.voteAverage!, tm.voteCount),
  ];
}

/// Score stats: one ring out of 10 per rating source, side by side.
SimklDetailSection? simklScoreStatsSection(SimklDetailData data, SimklDetailHost host) {
  final sources = simklScoreSources(data);
  if (sources.isEmpty) return null;
  return SimklDetailSection(SimklSectionType.scoreStats, SimklScoreRings(sources: sources));
}

/// The rating sources as score rings in one row.
class SimklScoreRings extends StatelessWidget {
  final List<SimklScoreSource> sources;

  const SimklScoreRings({super.key, required this.sources});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(simklDetailPadding, 4, simklDetailPadding, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final s in sources) Expanded(child: SimklScoreRing(source: s)),
        ],
      ),
    );
  }
}

/// One rating source: the service's logo, a ring filled to rating / 10 in the service's colour
/// with the score in its centre, the votes under it.
class SimklScoreRing extends StatelessWidget {
  static const double maxSize = 78;

  final SimklScoreSource source;

  const SimklScoreRing({super.key, required this.source});

  /// The ring's colours: a gradient for TMDB, the brand colour for the others (Simkl's black and
  /// white follows the theme; MyAnimeList's blue is lightened on a dark background).
  static List<Color> colorsOf(SimklScoreService service, ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return switch (service) {
      SimklScoreService.simkl => [scheme.onSurface],
      SimklScoreService.imdb => const [Color(0xFFF5C518)],
      SimklScoreService.mal => [dark ? const Color(0xFF7B9BE8) : const Color(0xFF2E51A2)],
      SimklScoreService.tmdb => const [Color(0xFF90CEA1), Color(0xFF3CBEC9), Color(0xFF01B4E4)],
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = colorsOf(source.service, scheme);
    final value = (source.rating / 10).clamp(0.0, 1.0);
    final votes = source.votes == null || source.votes == 0 ? S.current.Skd_Votes_None : SimklFormat.votes(source.votes!);
    final score = SimklFormat.score(source.rating);
    return Semantics(
      label: S.current.Skcu_Score_Semantics(source.name, score, votes),
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: 24, child: Center(child: SimklScoreLogo(source.service))),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) {
              final size = box.maxWidth.isFinite ? (box.maxWidth - 8).clamp(48.0, maxSize) : maxSize;
              return SizedBox.square(
                dimension: size,
                child: CustomPaint(
                  painter: SimklRingPainter(
                    value: value,
                    colors: colors,
                    track: colors.last.withValues(alpha: scheme.brightness == Brightness.dark ? 0.22 : 0.16),
                    stroke: size / 12,
                  ),
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(size / 6),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          score,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Text(
            votes,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// A circular track and, from the top clockwise, an arc over [value] of it (one colour, or a
/// sweep gradient), with round ends.
class SimklRingPainter extends CustomPainter {
  final double value;
  final List<Color> colors;
  final Color track;
  final double stroke;

  const SimklRingPainter({required this.value, required this.colors, required this.track, required this.stroke});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2);
    canvas.drawArc(
      arcRect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    if (value <= 0) return;
    final sweep = 2 * math.pi * value;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    if (colors.length == 1) {
      paint.color = colors.single;
    } else {
      paint.shader = SweepGradient(
        colors: colors,
        endAngle: sweep,
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect);
    }
    canvas.drawArc(arcRect, -math.pi / 2, sweep, false, paint);
  }

  @override
  bool shouldRepaint(SimklRingPainter old) =>
      old.value != value || old.track != track || old.stroke != stroke || !listEquals(old.colors, colors);
}

/// The service's logo above its ring: the IMDb and TMDB word marks, Simkl's and MyAnimeList's
/// icons with their names. A text badge when the picture cannot be read.
class SimklScoreLogo extends StatelessWidget {
  static const imdbAsset = 'assets/images/imdb-logo.png';
  static const tmdbAsset = 'assets/images/tmdb-logo.png';
  static const simklAsset = 'assets/images/simkl-icon.png';
  static const malAsset = 'assets/images/mal-icon.png';

  final SimklScoreService service;

  const SimklScoreLogo(this.service, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = SimklScoreSource(service, 0, null).name;
    Widget picture(String asset, double height, Widget fallback, {BorderRadius? radius}) {
      final image = Image.asset(
        asset,
        height: height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => fallback,
      );
      return radius == null ? image : ClipRRect(borderRadius: radius, child: image);
    }

    Widget iconAndName(String asset) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            picture(asset, 20, const SizedBox.shrink(), radius: BorderRadius.circular(5)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
            ),
          ],
        );

    return switch (service) {
      SimklScoreService.imdb => picture(imdbAsset, 22, const SimklScoreBadge.imdb()),
      SimklScoreService.tmdb => picture(tmdbAsset, 24, const SimklScoreBadge.tmdb()),
      SimklScoreService.simkl => iconAndName(simklAsset),
      SimklScoreService.mal => iconAndName(malAsset),
    };
  }
}

/// A text badge for a service whose logo cannot be read: IMDb's yellow one, TMDB's gradient pill.
class SimklScoreBadge extends StatelessWidget {
  final String label;
  final Gradient gradient;
  final Color text;
  final BorderRadius radius;

  const SimklScoreBadge.imdb({super.key})
      : label = 'IMDb',
        gradient = const LinearGradient(colors: [Color(0xFFF5C518), Color(0xFFF5C518)]),
        text = Colors.black,
        radius = const BorderRadius.all(Radius.circular(4));

  const SimklScoreBadge.tmdb({super.key})
      : label = 'TMDB',
        gradient = const LinearGradient(colors: [Color(0xFF90CEA1), Color(0xFF01B4E4)]),
        text = const Color(0xFF0D253F),
        radius = const BorderRadius.all(Radius.circular(12));

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(gradient: gradient, borderRadius: radius),
      child: Text(label, style: TextStyle(color: text, fontWeight: FontWeight.w900, fontSize: 13, height: 1.2)),
    );
  }
}
