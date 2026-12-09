import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import 'package:mwl_commons/src/model/html/anime_detailed_html.dart';
import 'package:mwl_commons/src/services/html_parser.dart';

void main() {
  // The links and streaming blocks of MAL's Frieren page (anime 52991), December 2026.
  final page = html.parse(File('test/units/streaming-icons/mal_sidebar_links.html').readAsStringSync());

  test('each streaming platform takes the icon the MAL page gives it', () {
    final links = HtmlParsers.parseAnimeDetailedHtml(page).streamingPlatforms!;
    expect(links, hasLength(19));
    expect(links.first.name, 'Crunchyroll');
    expect(links.first.imageUrl, 'https://images.justwatch.com/icon/324213205/s100');
    expect(links.first.linkType, LinkType.streaming);
    for (final link in links) {
      expect(link.imageUrl, startsWith('https://'), reason: link.name);
      expect(link.imageUrl, isNot(contains('dailyanimelist')));
    }
  });

  test('a platform without an image gets none (the app shows a link icon)', () {
    final doc = html.parse('<div class="broadcasts"><div class="broadcast">'
        '<a href="https://x.example" title="X"><div class="caption">X</div></a></div></div>');
    final links = HtmlParsers.parseAnimeDetailedHtml(doc).streamingPlatforms!;
    expect(links.single.imageUrl, isEmpty);
  });

  test('resources keep the MAL page icons', () {
    final links = HtmlParsers.parseAnimeDetailedHtml(page).resources!;
    expect(links, isNotEmpty);
    expect(links.where((l) => l.imageUrl!.isNotEmpty).every((l) => l.imageUrl!.contains('myanimelist.net')), isTrue);
  });
}
