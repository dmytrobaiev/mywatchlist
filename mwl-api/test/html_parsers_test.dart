import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:mwl_commons/mwl_commons.dart';
import 'package:test/test.dart';

void main() {
  group('AnimeDetailHtml & parseAnimeDetailedHtml (F-33)', () {
    test('manga AnimeDetailHtml JSON round-trip succeeds with null trailer and null resources', () {
      final original = AnimeDetailHtml(
        title: 'Berserk',
        mainPicture: 'https://cdn.myanimelist.net/images/manga/1/157897.jpg',
        trailer: null,
        resources: null,
        availableAt: const [],
        mangaCharacters: [
          MangaCharacters(
            character: CharacterNode(
              image: 'https://cdn.myanimelist.net/images/characters/1.jpg',
              name: Link(name: 'Guts', url: 'https://myanimelist.net/character/422/Guts'),
              role: 'Main',
            ),
          ),
        ],
      );

      final encoded = jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>;
      expect(encoded['trailer'], isNull);
      expect(encoded['resources'], isNull);

      final decoded = AnimeDetailHtml.fromJson(encoded);
      expect(decoded.title, 'Berserk');
      expect(decoded.trailer, isNull);
      expect(decoded.resources, isNull);
      expect(decoded.mangaCharacters, hasLength(1));
      expect(decoded.mangaCharacters!.single.character.name.name, 'Guts');
    });

    test('parseAnimeDetailedHtml without .external_links does not throw StateError', () {
      final doc = html_parser.parse('''
        <html><body>
          <h1 class="h1 edit-info"><span itemprop="name">Minimal Manga</span></h1>
          <div class="leftside"><img itemprop="image" data-src="https://img.test/cover.jpg" /></div>
        </body></html>
      ''');

      final parsed = HtmlParsers.parseAnimeDetailedHtml(doc, type: ContentType.manga);
      expect(parsed.title, 'Minimal Manga');
      expect(parsed.trailer, isNull);
      expect(parsed.availableAt, isEmpty);
      expect(parsed.resources, isEmpty);

      final roundTrip = AnimeDetailHtml.fromJson(
        jsonDecode(jsonEncode(parsed.toJson())) as Map<String, dynamic>,
      );
      expect(roundTrip.title, 'Minimal Manga');
      expect(roundTrip.trailer, isNull);
      expect(roundTrip.resources, isEmpty);
    });
  });

  group('UserHistoryList & parseUserHistory (F-33)', () {
    test('UserHistoryList.fromJson aligns with toJson() map shape', () {
      final list = UserHistoryList(histories: [
        UserHistory(
          id: 21,
          title: 'One Piece',
          history: 'Watched episode 1000',
          category: 'anime',
          time: '1 hour ago',
        ),
      ]);

      final json = jsonDecode(jsonEncode(list.toJson())) as Map<String, dynamic>;
      final restored = UserHistoryList.fromJson(json);
      expect(restored.histories, hasLength(1));
      expect(restored.histories.single.id, 21);
      expect(restored.histories.single.title, 'One Piece');
      expect(restored.histories.single.category, 'anime');
    });

    test('parseUserHistory skips rows with fewer than 2 td.borderClass cells without RangeError', () {
      final doc = html_parser.parse('''
        <html><body>
          <div class="history_content_wrapper">
            <table>
              <tr><td class="borderClass"><a href="/anime.php?id=1">Malformed single cell</a></td></tr>
              <tr>
                <td class="borderClass"><a href="/anime.php?id=5114">FMAB</a> ep. 12</td>
                <td class="borderClass">2 hours ago</td>
              </tr>
            </table>
          </div>
        </body></html>
      ''');

      final result = HtmlParsers.parseUserHistory(doc);
      expect(result.histories, hasLength(1));
      expect(result.histories.single.id, 5114);
      expect(result.histories.single.title, 'FMAB');
      expect(result.histories.single.time, '2 hours ago');
    });
  });

  group('parseGenres (F-33)', () {
    test('handles fewer than 4 blocks, short hrefs, and preserves Sci-Fi hyphen', () {
      final doc = html_parser.parse('''
        <html><body>
          <div class="genre-link">
            <a href="/anime/genre/24/Sci-Fi">Sci-Fi (3,456)</a>
            <a href="/anime/genre/1/Action">Action (5,000)</a>
            <a href="/broken">Broken Link (10)</a>
            <a href="/anime/genre/notanid/Bad">Bad (1)</a>
          </div>
        </body></html>
      ''');

      final result = HtmlParsers.parseGenres(doc);
      expect(result.categories, hasLength(1));
      expect(result.categories.single.type, 'Genres');
      final genres = result.categories.single.genres;
      expect(genres, hasLength(2));
      expect(genres[0].id, 24);
      expect(genres[0].name, 'Sci-Fi');
      expect(genres[0].count, 3456);
      expect(genres[1].id, 1);
      expect(genres[1].name, 'Action');
      expect(genres[1].count, 5000);
    });

    test('returns empty categories on empty page without RangeError', () {
      final result = HtmlParsers.parseGenres(html_parser.parse('<html></html>'));
      expect(result.categories, isEmpty);
    });
  });

  group('News, Featured, Tags parsers (F-33)', () {
    test('parseAnimeNewsOrFeatured keeps items without image and parses previous pagination link', () {
      final doc = html_parser.parse('''
        <html><body>
          <div class="news-unit">
            <p class="title"><a href="https://myanimelist.net/news/12345">No Image News</a></p>
            <div class="text">Summary text</div>
          </div>
          <div class="pagination ac">
            <a class="link" href="?p=1">1</a>
            <a class="link current" href="?p=2">2</a>
            <a class="link" href="?p=3">3</a>
          </div>
        </body></html>
      ''');

      final result = HtmlParsers.parseAnimeNewsOrFeatured(doc);
      expect(result.newsorfeatured, hasLength(1));
      expect(result.newsorfeatured.single.id, 12345);
      expect(result.newsorfeatured.single.title, 'No Image News');
      expect(result.newsorfeatured.single.imageUrl, '');
      expect(result.paging.previous, '?p=1');
      expect(result.paging.next, '?p=3');
    });

    test('parseAnimeFeaturedTags and parseAnimeNewsTags handle missing attributes safely', () {
      final featuredDoc = html_parser.parse('''
        <div class="news-tags-table">
          <div class="tag-list">
            <a class="tag-name-link"><span class="tag-name">Missing Href</span></a>
          </div>
        </div>
      ''');
      final featuredTags = HtmlParsers.parseAnimeFeaturedTags(featuredDoc);
      expect(featuredTags.tags, hasLength(1));
      expect(featuredTags.tags.single.name, 'Missing Href');
      expect(featuredTags.tags.single.url, '');

      final newsDoc = html_parser.parse('''
        <div class="menu-category-tags">
          <button class="btn-category">No data-id</button>
        </div>
      ''');
      final newsTags = HtmlParsers.parseAnimeNewsTags(newsDoc);
      expect(newsTags.categories, isEmpty);
    });
  });

  group('parseClubList & parseUserSearch (F-33)', () {
    test('parseClubList handles malformed data-srcset and cid with extra query params', () {
      final doc = html_parser.parse('''
        <table class="club-list">
          <tr class="table-data">
            <td>
              <img data-srcset="https://img/a.jpg 1x,https://img/foo2x.jpg" data-src="https://img/fallback.jpg" />
              <a class="fw-b" href="clubs.php?action=view&cid=789&tab=main">Test Club</a>
            </td>
            <td>1,234</td>
          </tr>
        </table>
      ''');

      final result = HtmlParsers.parseClubList(doc);
      final clubs = result['clubs'] as List<Map<String, dynamic>>;
      expect(clubs, hasLength(1));
      expect(clubs.single['id'], 789);
      expect(clubs.single['name'], 'Test Club');
      expect(clubs.single['imgUrl'], 'https://img/fallback.jpg');
    });

    test('parseUserSearch extracts clean username ignoring subpaths/query/fragments and reads data-src', () {
      final doc = html_parser.parse('''
        <html><body>
          <table><tr>
            <td class="borderClass">
              <a href="https://myanimelist.net/profile/Alice/friends?x=1#top">Alice</a>
              <img data-src="https://img/alice.jpg" />
            </td>
            <td class="borderClass">
              <a href="/profile/Bob?ref=search#bio">Bob</a>
              <img src="https://img/bob.jpg" />
            </td>
          </tr></table>
        </body></html>
      ''');

      final result = HtmlParsers.parseUserSearch(doc);
      expect(result.users.map((u) => u.username), ['Alice', 'Bob']);
      expect(result.users[0].imageUrl, 'https://img/alice.jpg');
      expect(result.users[1].imageUrl, 'https://img/bob.jpg');

      final fallbackDoc = html_parser.parse('''
        <html><body>
          <a href="/profile/Charlie/reviews"><img data-src="https://img/charlie.jpg" /></a>
        </body></html>
      ''');
      final fallbackResult = HtmlParsers.parseUserSearch(fallbackDoc);
      expect(fallbackResult.users.single.username, 'Charlie');
      expect(fallbackResult.users.single.imageUrl, 'https://img/charlie.jpg');
    });
  });

  group('Interest Stacks & _getBefore (F-33)', () {
    test('parseInterestStackContent does not treat Restacks count as updatedAt', () {
      final doc = html_parser.parse('''
        <div class="stacks">
          <div class="column-item">
            <a href="https://myanimelist.net/stacks/100"></a>
            <div class="detail">
              <div class="title">Stack One</div>
              <div class="stat">12 Entries · 5 Restacks</div>
            </div>
          </div>
          <div class="column-item">
            <a href="https://myanimelist.net/stacks/101"></a>
            <div class="detail">
              <div class="title">Stack Two</div>
              <div class="stat">8 Entries · 2 Restacks · 3 days ago</div>
            </div>
          </div>
        </div>
      ''');

      final stacks = HtmlParsers.parseInterestStackContent(doc);
      expect(stacks, hasLength(2));
      expect(stacks[0]['entries'], 12);
      expect(stacks[0]['reStacks'], 5);
      expect(stacks[0]['updatedAt'], isNull);
      expect(stacks[1]['updatedAt'], '3 days ago');
    });

    test('parseInterestStackDetail extracts both createdAt and updatedAt (endPattern == null)', () {
      final doc = html_parser.parse('''
        <div class="stacks-detail">
          <h2 class="title">My Stack</h2>
          <div class="information">
            <a href="/profile/Alice">Alice</a>
            <span>by</span>
            Created Jan 1, 2025 | Updated Feb 2, 2025
          </div>
        </div>
      ''');

      final detail = HtmlParsers.parseInterestStackDetail(doc);
      expect(detail['username'], 'Alice');
      expect(detail['createdAt'], 'Created Jan 1, 2025');
      expect(detail['updatedAt'], 'Updated Feb 2, 2025');
    });
  });

  group('PageParsers.toPacific DST (F-33)', () {
    test('transitions cleanly at spring-forward and fall-back UTC instants', () {
      // 2026: DST starts Mar 8 02:00 PST (10:00 UTC) -> 03:00 PDT
      expect(
        PageParsers.toPacific(DateTime.utc(2026, 3, 8, 9, 59)),
        DateTime.utc(2026, 3, 8, 1, 59),
      );
      expect(
        PageParsers.toPacific(DateTime.utc(2026, 3, 8, 10, 0)),
        DateTime.utc(2026, 3, 8, 3, 0),
      );

      // 2026: DST ends Nov 1 02:00 PDT (09:00 UTC) -> 01:00 PST
      expect(
        PageParsers.toPacific(DateTime.utc(2026, 11, 1, 8, 59)),
        DateTime.utc(2026, 11, 1, 1, 59),
      );
      expect(
        PageParsers.toPacific(DateTime.utc(2026, 11, 1, 9, 0)),
        DateTime.utc(2026, 11, 1, 1, 0),
      );
      expect(
        PageParsers.toPacific(DateTime.utc(2026, 11, 1, 9, 30)),
        DateTime.utc(2026, 11, 1, 1, 30),
      );
    });
  });
}
