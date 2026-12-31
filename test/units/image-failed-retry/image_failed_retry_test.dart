import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';

void main() {
  final evicted = <(String, String?)>[];
  late Future<void> Function(String, String?) original;
  setUp(() {
    evicted.clear();
    original = AppImage.evictFile;
    AppImage.evictFile = (url, key) async => evicted.add((url, key));
  });
  tearDown(() => AppImage.evictFile = original);

  test('a failed picture loses its disk copies once per failure', () {
    const url = 'https://cdn.myanimelist.net/images/anime/1.jpg';
    final failure = Exception('Invalid image data');
    AppImage.dropFailed(url, failure, maxDiskWidth: 300);
    AppImage.dropFailed(url, failure, maxDiskWidth: 300);
    expect(evicted, [(url, null), (url, 'resized_w300_$url')], reason: 'rebuilt: removed once');

    AppImage.dropFailed(url, Exception('Invalid image data'));
    expect(evicted.last, (url, null), reason: 'a new failure removes again');
    expect(evicted, hasLength(3));
  });

  testWidgets('a picture that cannot be shown is removed from the disk cache', (tester) async {
    const url = 'https://example.invalid/broken.jpg';
    await tester.pumpWidget(const MaterialApp(
      home: AppImage(url: url, width: 100, height: 150, maxDiskWidth: 200),
    ));
    final image = tester.widget<Image>(find.byType(Image));
    image.errorBuilder!(tester.element(find.byType(Image)), Exception('Invalid image data'), null);
    expect(evicted, [(url, null), (url, 'resized_w200_$url')]);
    // The disk cache has no plugin in tests: its failure is not this test's.
    while (tester.takeException() != null) {}
  });
}
