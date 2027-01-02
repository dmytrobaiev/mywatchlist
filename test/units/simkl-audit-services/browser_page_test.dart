import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/SimKl/scrapper/simkl_browser_page.dart';

void main() {
  group('S6 answer without JSON', () {
    test('the id, the status and the raw body are split on the first two newlines', () {
      final read = SimklBrowserPage.decodeMessage('12\n200\n<html>\n"quoted" \\ body</html>')!;
      expect(read.id, 12);
      expect(read.answer.statusCode, 200);
      expect(read.answer.body, '<html>\n"quoted" \\ body</html>');
    });

    test('a fetch error has status 0 and a malformed message is ignored', () {
      expect(SimklBrowserPage.decodeMessage('3\n0\nTypeError')!.answer.statusCode, 0);
      expect(SimklBrowserPage.decodeMessage('no header'), isNull);
      expect(SimklBrowserPage.decodeMessage('x\n200\nbody'), isNull);
    });
  });

  group('S13 challenge passed', () {
    test('needs a real title on simkl.com', () {
      expect(SimklBrowserPage.isPastChallenge('Frieren - Simkl', 'simkl.com'), isTrue);
      expect(SimklBrowserPage.isPastChallenge('Frieren', 'www.simkl.com'), isTrue);
      expect(SimklBrowserPage.isPastChallenge('', 'simkl.com'), isFalse, reason: 'Cloudflare redirect');
      expect(SimklBrowserPage.isPastChallenge('Just a moment...', 'simkl.com'), isFalse);
      expect(SimklBrowserPage.isPastChallenge('Webpage not available', ''), isFalse, reason: 'offline page');
      expect(SimklBrowserPage.isPastChallenge(null, 'simkl.com'), isFalse);
      expect(SimklBrowserPage.isPastChallenge('Evil', 'notsimkl.com'), isFalse);
    });
  });
}
