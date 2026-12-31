import 'package:mywatchlist/domain/models/constants.dart' show TabType;
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_sections.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/more_info_widget.dart';

/// Every other field (dates, source, rating, titles…). Same body as the
/// More Info modal of the header (`actions/more_info_modal.dart`).
DetailSection? moreInfoSection(DetailData data) {
  final content = data.content;
  if (content == null) return null;
  return DetailSection(
    TabType.More_Info,
    MoreInfoWidget(
      anime: content,
      additionalTitles: data.html?['additionalTitles'],
      html: data.html,
      horizPadding: detailHorizPadding,
      category: data.category,
    ),
  );
}
