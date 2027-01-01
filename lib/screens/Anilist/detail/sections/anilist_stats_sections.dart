import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_host.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_widgets.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart' show AnilistMediaQuery, AnilistRange;
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_chips.dart' show openAnilistBrowse;
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_format.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_result_tiles.dart' show anilistScoreRole;
import 'package:mywatchlist/widgets/common/app_colors.dart';

/// Opens the titles a ranking counts: same sort, season / year and format.
void openAnilistRanking(BuildContext context, AnilistMediaDetail d, AnilistRanking r) {
  final year = r.allTime ? null : r.year;
  openAnilistBrowse(
    context,
    AnilistMediaFormat.ranking(r).replaceFirst(RegExp(r'^\S*\s'), ''),
    AnilistMediaQuery(
      category: d.category,
      sort: r.rated ? 'SCORE_DESC' : 'POPULARITY_DESC',
      season: year == null ? null : r.season,
      seasonYear: r.season == null ? null : year,
      years: year != null && r.season == null ? AnilistRange(min: year, max: year) : AnilistRange.any,
      formats: r.format == null ? const [] : [r.format!],
    ),
  );
}

/// The statuses of AniList's list, in the MAL page's order of its bars.
const List<String> _statusOrder = ['CURRENT', 'PLANNING', 'COMPLETED', 'PAUSED', 'DROPPED', 'REPEATING'];

/// Stats: the users' list statuses as the MAL page's bars, the rankings (a tap opens the
/// ranking) and the activity of the last days (`trends`).
AnilistDetailSection? anilistStatsSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null) return null;
  final statuses = d.statusDistribution.values.fold<int>(0, (a, b) => a + b);
  final rankings = [...d.rankings]
    ..sort((a, b) => a.scope != b.scope ? a.scope.compareTo(b.scope) : a.rank.compareTo(b.rank));
  final trends = [for (final t in d.trends.reversed) t];
  if (statuses == 0 && rankings.isEmpty && trends.length < 2) return null;
  return AnilistDetailSection(
    AnilistSectionType.stats,
    Builder(builder: (context) {
      final theme = Theme.of(context);
      final colors = AppColors.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (statuses > 0) AnilistStatusBars(detail: d, total: statuses),
          if (rankings.isNotEmpty) ...[
            const SizedBox(height: 18),
            _subtitle(context, S.current.Amp_Rankings),
            for (final r in rankings.take(8))
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding + 10),
                leading: Icon(r.rated ? Icons.star_rounded : Icons.favorite_rounded,
                    color: r.rated ? colors.score.color : colors.danger.color),
                title: Text(AnilistMediaFormat.ranking(r), style: theme.textTheme.bodyMedium),
                subtitle: r.format == null ? null : Text(AnilistLabels.format(r.format!)),
                onTap: () => openAnilistRanking(context, d, r),
              ),
          ],
          if (trends.length >= 2) ...[
            const SizedBox(height: 18),
            _subtitle(context, S.current.Alt_Trends),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding + 10),
              child: SizedBox(
                height: 120,
                child: CustomPaint(
                  painter: AnilistTrendPainter(
                    values: [for (final t in trends) t.trending.toDouble()],
                    line: theme.colorScheme.primary,
                    fill: theme.colorScheme.primary.withValues(alpha: 0.12),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(anilistDetailPadding + 10, 6, anilistDetailPadding + 10, 0),
              child: Row(children: [
                Text(AnilistMediaFormat.date(_day(trends.first.date)), style: theme.textTheme.labelSmall),
                const Spacer(),
                Text(AnilistMediaFormat.date(_day(trends.last.date)), style: theme.textTheme.labelSmall),
              ]),
            ),
          ],
        ],
      );
    }),
  );
}

String _day(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)}';
}

Widget _subtitle(BuildContext context, String text) => Padding(
      padding: const EdgeInsets.fromLTRB(anilistDetailPadding + 10, 0, anilistDetailPadding, 6),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    );

/// The MAL page's list-status bars, from AniList's `stats.statusDistribution`.
class AnilistStatusBars extends StatelessWidget {
  final AnilistMediaDetail detail;
  final int total;
  static const double _maxBar = 150;

  const AnilistStatusBars({super.key, required this.detail, required this.total});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final entries = [
      for (final k in _statusOrder)
        if ((detail.statusDistribution[k] ?? 0) > 0) (k, detail.statusDistribution[k]!),
    ];
    final most = entries.fold<int>(1, (m, e) => math.max(m, e.$2));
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
                for (final (status, n) in entries)
                  Expanded(
                    child: Semantics(
                      label: '${AnilistLabels.listStatus(status, anime: detail.isAnime)}: ${AnilistMediaFormat.number(n)}',
                      excludeSemantics: true,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(AnilistMediaFormat.percent((n * 100 / total).round()), style: small),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            height: (n / most * _maxBar).clamp(2.0, _maxBar),
                            width: 22,
                            decoration: BoxDecoration(
                              color: colors.statusOf(status)?.color ?? scheme.primary,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                            ),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 30,
                            child: Text(AnilistLabels.listStatus(status, anime: detail.isAnime),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall),
                          ),
                          Text(AnilistMediaFormat.compact(n), style: theme.textTheme.labelMedium),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '${S.current.Smp_Total} ${AnilistMediaFormat.number(total)}',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Score stats: AniList's average and mean scores in rings, then the score distribution (10
/// to 100) on anilist.co's red / amber / green scale.
AnilistDetailSection? anilistScoreStatsSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null) return null;
  final votes = d.scoreDistribution.values.fold<int>(0, (a, b) => a + b);
  if (votes == 0 && d.weightedScore == null && d.meanScore == null) return null;
  return AnilistDetailSection(
    AnilistSectionType.scoreStats,
    Builder(builder: (context) {
      final theme = Theme.of(context);
      Widget ring(String label, int score) {
        final role = anilistScoreRole(context, score);
        return Expanded(
          child: Column(children: [
            AnilistScoreRing(
              score: score,
              color: role.color,
              size: 72,
              label: Text(
                AnilistMediaFormat.percent(score),
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 8),
            Text(label, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ]),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (d.weightedScore != null || d.meanScore != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding),
              child: Row(children: [
                if (d.weightedScore != null) ring(S.current.Amp_Average, d.weightedScore!),
                if (d.meanScore != null) ring(S.current.Amp_Mean, d.meanScore!),
              ]),
            ),
          if (votes > 0) ...[
            const SizedBox(height: 18),
            AnilistScoreBars(distribution: d.scoreDistribution),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '${AnilistMediaFormat.number(votes)} ${S.current.Dh_Users}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ],
      );
    }),
  );
}

/// Ten bars (10 to 100) on anilist.co's red / amber / green scale, the count on top.
class AnilistScoreBars extends StatelessWidget {
  const AnilistScoreBars({super.key, required this.distribution});

  final Map<int, int> distribution;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final most = distribution.values.fold<int>(1, math.max);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding),
      child: SizedBox(
        height: 150,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var score = 10; score <= 100; score += 10)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(AnilistMediaFormat.compact(distribution[score] ?? 0),
                            maxLines: 1, style: theme.textTheme.labelSmall),
                      ),
                      const SizedBox(height: 2),
                      Container(
                        height: 4 + 96 * (distribution[score] ?? 0) / most,
                        decoration: BoxDecoration(
                          color: anilistScoreRole(context, score).color,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text('$score', style: theme.textTheme.labelSmall),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A line of the daily values, filled under it.
class AnilistTrendPainter extends CustomPainter {
  AnilistTrendPainter({required this.values, required this.line, required this.fill});

  final List<double> values;
  final Color line;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final top = values.reduce(math.max);
    final low = values.reduce(math.min);
    final span = top - low == 0 ? 1 : top - low;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - 4 - (size.height - 8) * (values[i] - low) / span;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    final area = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(AnilistTrendPainter old) => !listEquals(old.values, values) || old.line != line;
}
