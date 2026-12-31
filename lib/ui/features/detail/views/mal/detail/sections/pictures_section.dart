import 'package:mywatchlist/domain/models/constants.dart' show TabType;
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_sections.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/animepictures.dart';

/// Official pictures.
DetailSection? picturesSection(DetailData data) {
  final pictures = data.content?.pictures;
  if (pictures == null || pictures.isEmpty) return null;
  return DetailSection(
    TabType.Pictures,
    AnimePictures(pictures: pictures),
  );
}
