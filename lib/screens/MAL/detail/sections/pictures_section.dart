import 'package:mywatchlist/constants/constants.dart' show TabType;
import 'package:mywatchlist/screens/MAL/detail/detail_data.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_sections.dart';
import 'package:mywatchlist/widgets/MAL/content/animepictures.dart';

/// Official pictures.
DetailSection? picturesSection(DetailData data) {
  final pictures = data.content?.pictures;
  if (pictures == null || pictures.isEmpty) return null;
  return DetailSection(
    TabType.Pictures,
    AnimePictures(pictures: pictures),
  );
}
