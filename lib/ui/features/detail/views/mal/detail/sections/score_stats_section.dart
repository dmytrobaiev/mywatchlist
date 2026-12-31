import 'package:mywatchlist/domain/models/constants.dart' show TabType;
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_sections.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/scorestatisticswidget.dart';

/// Score distribution (Jikan, loaded by the widget itself); MAL's score
/// figures when Jikan fails.
DetailSection? scoreStatsSection(DetailData data) {
  if (!data.hasContent) return null;
  return DetailSection(
    TabType.ScoreStats,
    ScoreStatisticsWidget(
      horizPadding: detailHorizPadding,
      category: data.category,
      id: data.id,
      mal: data.content,
    ),
  );
}
