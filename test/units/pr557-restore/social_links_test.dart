import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:line_icons/line_icons.dart';
import 'package:mywatchlist/widgets/common/social_links.dart';

void main() {
  test('finds written links, bare site links and @handles, once each', () {
    const about = '''
Twitter: @kamiya_hiroshi
Official blog: https://ameblo.jp/kamiya-blog/
Instagram: https://www.instagram.com/hiroshi.kamiya/.
YouTube youtube.com/@kamiya_channel and again https://youtube.com/@kamiya_channel
Profile on https://myanimelist.net/people/118
''';
    final links = findSocialLinks(about, extra: ['https://www.aoni.co.jp/']);
    expect(links.map((l) => l.label), [
      'aoni.co.jp',
      'Blog',
      'Instagram',
      'YouTube',
      'X (Twitter)',
    ]);
    expect(links.firstWhere((l) => l.label == 'X (Twitter)').url, 'https://x.com/kamiya_hiroshi');
    expect(links.firstWhere((l) => l.label == 'Instagram').icon, LineIcons.instagram);
    expect(links.first.icon, Icons.language_rounded);
    expect(links.firstWhere((l) => l.label == 'Instagram').url, 'https://www.instagram.com/hiroshi.kamiya/');
  });

  test('nothing to show', () {
    expect(findSocialLinks('No links here, just a biography.'), isEmpty);
  });
}
