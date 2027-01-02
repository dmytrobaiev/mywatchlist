import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/SimKl/scrapper/simkl_page_parser.dart';

String fixture(String name) => File('test/units/simkl-episode-page/fixtures/$name').readAsStringSync();

void main() {
  test('an anime episode page gives its titles, info line, synopsis, picture and reactions', () {
    final page = parseSimklEpisodePage(fixture('simkl_episode_frieren_5.html'))!;
    expect(page.title, 'Phantoms of the Dead');
    expect(page.otherTitles, ['Shisha no Gen`ei', '死者の幻影', 'Mirages']);
    expect(page.description, startsWith('Frieren and Fern investigate ghost sightings'));
    expect(page.imageUrl, 'https://simkl.in/episodes/14/1464327996fd086434_w.jpg');
    expect(page.aired, 'October 6, 2023');
    expect(page.rating, 'PG-13');
    expect(page.runtime, 25);
    expect(page.network, 'Nippon TV');
    expect(page.reactions.map((r) => r.name), ['Upvote', 'Funny', 'Love', 'Surprised', 'Angry', 'Sad']);
    expect(page.reactions.first.count, 1);
    expect(page.reactions.first.emojiUrl, 'https://eu.simkl.in/emoji/upvote-512x512.png');
    expect(page.responses, 2);
  });

  test('a show episode page reads the same blocks', () {
    final page = parseSimklEpisodePage(fixture('simkl_episode_got_s1e3.html'))!;
    expect(page.title, 'Lord Snow');
    expect(page.description, startsWith('Jon impresses Tyrion at Castle Black'));
    expect(page.imageUrl, startsWith('https://simkl.in/episodes/'));
    expect(page.aired, 'May 1, 2011');
    expect(page.rating, 'TV-MA');
    expect(page.runtime, 57);
    expect(page.network, 'HBO');
    expect(page.reactionCount, 6);
    expect(page.responses, 6);
  });

  test('a page without any episode block gives null, never an exception', () {
    expect(parseSimklEpisodePage('<html><body><p>Just a moment...</p></body></html>'), isNull);
    expect(parseSimklEpisodePage(''), isNull);
  });
}
