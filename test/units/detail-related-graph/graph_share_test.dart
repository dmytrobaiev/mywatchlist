import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/ui/core/widgets/graph/graph_share.dart';

void main() {
  group('share helpers', () {
    test('capture ratio is sharp when small and bounded when large', () {
      expect(graphCaptureRatio(400, 300), 3);
      expect(graphCaptureRatio(8000, 2000), closeTo(0.512, 0.001));
      expect(graphCaptureRatio(1e9, 10), 0.25);
      expect(graphCaptureRatio(0, 0), 1);
    });

    test('file stems are safe and never empty', () {
      expect(safeFileStem('Bakemonogatari: 2/3!'), 'Bakemonogatari_2_3');
      expect(safeFileStem('???'), 'anime_graph');
      expect(safeFileStem('日本語 タイトル'), '日本語_タイトル');
      expect(safeFileStem('a' * 100).length, 60);
    });

    test('gallery names carry a timestamp so saves never overwrite', () {
      expect(
          graphGalleryName(
              'Bakemonogatari: 2/3!', DateTime(2026, 11, 3, 9, 5, 7)),
          'Bakemonogatari_2_3_20261103_090507');
    });
  });
}
