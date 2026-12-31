import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/ui/features/profile/views/sections/about_section.dart'
    show formatAboutHtml;
import 'package:mywatchlist/ui/core/text/mal_content_linkifier.dart';
import 'package:mywatchlist/ui/features/social/widgets/forum/bbcode_widget.dart';

void main() {
  group('MalContentLinkifier.labelForUrl', () {
    test('formats recognized MAL entity URLs as lowercase "category, id"', () {
      expect(
        MalContentLinkifier.labelForUrl('https://myanimelist.net/stacks/32405'),
        'stacks, 32405',
      );
      expect(
        MalContentLinkifier.labelForUrl('https://myanimelist.net/anime/5114/Fullmetal_Alchemist'),
        'anime, 5114',
      );
      expect(
        MalContentLinkifier.labelForUrl('https://myanimelist.net/manga/2/Berserk'),
        'manga, 2',
      );
      expect(
        MalContentLinkifier.labelForUrl('https://myanimelist.net/character/7/Spike'),
        'character, 7',
      );
      expect(
        MalContentLinkifier.labelForUrl('https://myanimelist.net/people/9'),
        'people, 9',
      );
      expect(
        MalContentLinkifier.labelForUrl('https://myanimelist.net/profile/Xinil'),
        'profile, Xinil',
      );
      expect(
        MalContentLinkifier.labelForUrl('https://myanimelist.net/forum/?topicid=12345'),
        'forum, 12345',
      );
      expect(
        MalContentLinkifier.labelForUrl('https://myanimelist.net/clubs.php?cid=99'),
        'clubs, 99',
      );
      expect(
        MalContentLinkifier.labelForUrl('https://myanimelist.net/reviews.php?id=888'),
        'reviews, 888',
      );
    });

    test('rejects non-MAL URLs and spoofed hosts', () {
      expect(MalContentLinkifier.labelForUrl('https://example.com/stacks/32405'), isNull);
      expect(
        MalContentLinkifier.labelForUrl('https://evil.com/myanimelist.net/stacks/32405'),
        isNull,
      );
      expect(MalContentLinkifier.labelForUrl('https://myanimelist.net/stacks/abc'), isNull);
    });
  });

  group('MalContentLinkifier.linkifyHtml', () {
    test('converts bare URLs and raw-URL anchors while preserving custom labels and code blocks',
        () {
      final bare = MalContentLinkifier.linkifyHtml(
        'Check out https://myanimelist.net/stacks/32405.',
      );
      expect(
        bare,
        'Check out <a href="https://myanimelist.net/stacks/32405">stacks, 32405</a>.',
      );

      final rawAnchor = MalContentLinkifier.linkifyHtml(
        '<a href="https://myanimelist.net/stacks/32405">https://myanimelist.net/stacks/32405</a>',
      );
      expect(
        rawAnchor,
        '<a href="https://myanimelist.net/stacks/32405">stacks, 32405</a>',
      );

      const customLabel =
          '<a href="https://myanimelist.net/stacks/32405">My Favorite Stack</a>';
      expect(MalContentLinkifier.linkifyHtml(customLabel), customLabel);

      const linkedImg =
          '<a href="https://myanimelist.net/anime/1"><img src="https://cdn.example/a.jpg" /></a>';
      expect(MalContentLinkifier.linkifyHtml(linkedImg), linkedImg);

      const codeBlock = '<code>https://myanimelist.net/stacks/32405</code>';
      expect(MalContentLinkifier.linkifyHtml(codeBlock), codeBlock);
    });
  });

  group('MAL user content entry points', () {
    test('BbcodeWidget transforms bare MAL links, compacts [url], and parses stacks', () {
      const widget = BbcodeWidget(body: '');
      final transformed = widget.applyTransform(
        'See https://myanimelist.net/stacks/32405 and '
        '[url=https://myanimelist.net/anime/5114]FMAB[/url] and '
        '[url]https://myanimelist.net/anime/1[/url]',
      );
      expect(
        transformed,
        contains('<a href="https://myanimelist.net/stacks/32405">stacks, 32405</a>'),
      );
      expect(
        transformed,
        contains('<a href="https://myanimelist.net/anime/5114">FMAB</a>'),
      );
      expect(
        transformed,
        contains('<a href="https://myanimelist.net/anime/1">anime, 1</a>'),
      );

      final target = BbcodeWidget.parseMalUrl('https://myanimelist.net/stacks/32405');
      expect(target, isNotNull);
      expect(target!.kind, 'stacks');
      expect(target.value, '32405');
    });

    test('formatAboutHtml linkifies bare MAL URLs in profile bios', () {
      final html = formatAboutHtml('My stack: https://myanimelist.net/stacks/32405\nEnjoy!');
      expect(
        html,
        contains('<a href="https://myanimelist.net/stacks/32405">stacks, 32405</a>'),
      );
      expect(html, contains('<br>'));
    });

    testWidgets('LinkifiedUserText renders compact "category, id" display text', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: LinkifiedUserText(
              'Check https://myanimelist.net/stacks/32405 for more.',
              selectable: true,
            ),
          ),
        ),
      );
      expect(find.textContaining('stacks, 32405'), findsOneWidget);
      expect(find.textContaining('https://myanimelist.net'), findsNothing);
    });
  });
}
