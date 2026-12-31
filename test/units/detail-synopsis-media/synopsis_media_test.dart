import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mwl_commons/mwl_commons.dart' show LiveChartEpisode;
import 'package:mywatchlist/domain/models/constants.dart' show genresWidget;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart' show Genre;
import 'package:mywatchlist/ui/features/detail/widgets/mal/media_platforms.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/synopsis_widget.dart';
import 'package:mywatchlist/ui/core/widgets/common/translator.dart';

import '../../helpers/pump_app.dart';

void main() {
  setUp(() async {
    Translator.clearCache();
    Translator.translate = (text, {required from, required to}) async => '[$to] $text';
    ScheduleLinks.reset();
    await S.load(const Locale('fr', 'FR'));
  });

  tearDown(() async {
    await S.load(const Locale('en'));
    Intl.defaultLocale = 'en';
  });

  test('targetLanguage maps the app locale', () async {
    Intl.defaultLocale = 'fr_FR';
    expect(Translator.targetLanguage, 'fr');
    Intl.defaultLocale = 'ko_KR';
    expect(Translator.targetLanguage, 'ko');
    Intl.defaultLocale = 'en';
    expect(Translator.needsTranslation(), isFalse);
  });

  testWidgets('button translates then restores the original', (tester) async {
    Intl.defaultLocale = 'fr_FR';
    await pumpInApp(
      tester,
      TranslatorWidget(content: 'Hello', builder: (_, t) => Text(t)),
    );
    expect(find.text('Hello'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.translate));
    await tester.pumpAndSettle();
    expect(find.text('[fr] Hello'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.translate));
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsOneWidget);
  });

  testWidgets('autoTranslate translates at once', (tester) async {
    Intl.defaultLocale = 'fr_FR';
    await pumpInApp(
      tester,
      TranslatorWidget(
          content: 'Hello', autoTranslate: true, builder: (_, t) => Text(t)),
    );
    await tester.pumpAndSettle();
    expect(find.text('[fr] Hello'), findsOneWidget);
  });

  testWidgets('a failure keeps the original and reports', (tester) async {
    Intl.defaultLocale = 'fr_FR';
    Translator.translate = (text, {required from, required to}) async =>
        throw Exception('offline');
    Object? reported;
    await pumpInApp(
      tester,
      TranslatorWidget(
        content: 'Hello',
        autoTranslate: true,
        onError: (e) => reported = e,
        builder: (_, t) => Text(t),
      ),
    );
    await tester.pumpAndSettle();
    expect(reported, isNotNull);
    expect(find.text('Hello'), findsOneWidget);
  });

  testWidgets('no button when the app is in English', (tester) async {
    Intl.defaultLocale = 'en';
    await pumpInApp(
      tester,
      TranslatorWidget(content: 'Hello', builder: (_, t) => Text(t)),
    );
    expect(find.byIcon(Icons.translate), findsNothing);
  });

  test('RelatedLinks.fromLiveChart reads the known kinds', () {
    final links = RelatedLinks.fromLiveChart({
      'mal': 'https://myanimelist.net/anime/1',
      'anilist': 'https://anilist.co/anime/1',
      'anime-planet': 'https://anime-planet.com/x',
      'twitter': 'https://x.com/a',
    });
    expect(links?.anilist, 'https://anilist.co/anime/1');
    expect(links?.animePlanet, 'https://anime-planet.com/x');
    expect(links?.kitsu, isNull);
    expect(RelatedLinks.fromLiveChart({'twitter': 'x'}), isNull);
  });

  test('ScheduleLinks finds a MAL id once per season', () async {
    var calls = 0;
    ScheduleLinks.source = () async {
      calls++;
      return [
        const LiveChartEpisode(
          timestamp: 1,
          episode: 1,
          malId: 42,
          relatedLinks: {'kitsu': 'https://kitsu.app/anime/42'},
        ),
      ];
    };
    expect((await ScheduleLinks.forMalId(42))?.kitsu, 'https://kitsu.app/anime/42');
    expect(await ScheduleLinks.forMalId(7), isNull);
    expect(calls, 1);
  });

  testWidgets('SysonpsisWidget renders synopsis without Background block or expand arrow for short text',
      (tester) async {
    Intl.defaultLocale = 'en';
    await S.load(const Locale('en'));
    await pumpInApp(
      tester,
      SysonpsisWidget(
        synopsis: 'A short synopsis.',
        genres: [
          Genre(id: 1, name: 'Adventure'),
          Genre(id: 8, name: 'Drama'),
        ],
      ),
    );
    expect(find.text('A short synopsis.'), findsOneWidget);
    expect(find.text(S.current.Background), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_up), findsNothing);
  });

  testWidgets('genresWidget uses compact symmetric pills and hides dots on line wraps',
      (tester) async {
    await S.load(const Locale('en'));
    final genres = [
      Genre(id: 28, name: 'BL'),
      Genre(id: 8, name: 'Drama'),
      Genre(id: 10, name: 'Fantasy'),
      Genre(id: 27, name: 'Shounen'),
    ];
    const boxKey = ValueKey('genres-box');
    await pumpInApp(
      tester,
      Center(
        child: SizedBox(
          key: boxKey,
          width: 220,
          child: Center(
            child: Builder(
              builder: (context) => genresWidget(genres, 'anime', context),
            ),
          ),
        ),
      ),
    );

    final boxRect = tester.getRect(find.byKey(boxKey));
    final blRect = tester.getRect(find.ancestor(
      of: find.text('BL'),
      matching: find.byType(TextButton),
    ));
    final dramaRect = tester.getRect(find.ancestor(
      of: find.text('Drama'),
      matching: find.byType(TextButton),
    ));
    final fantasyRect = tester.getRect(find.ancestor(
      of: find.text('Fantasy'),
      matching: find.byType(TextButton),
    ));
    final shounenRect = tester.getRect(find.ancestor(
      of: find.text('Shounen'),
      matching: find.byType(TextButton),
    ));

    // Short labels must not be stretched to Material's 64px minimum button width.
    expect(blRect.width, lessThan(60));

    // Line 1 ("BL · Drama") has exact symmetric dot gap (7px) and is centered without a trailing dot.
    expect(blRect.center.dy, closeTo(dramaRect.center.dy, 0.5));
    expect(dramaRect.left - blRect.right, closeTo(7.0, 0.5));
    expect(blRect.left - boxRect.left, closeTo(boxRect.right - dramaRect.right, 0.5));

    // Line 2 ("Fantasy · Shounen") wrapped cleanly below line 1 with the same 7px dot gap.
    expect(fantasyRect.top, greaterThan(blRect.bottom));
    expect(fantasyRect.center.dy, closeTo(shounenRect.center.dy, 0.5));
    expect(shounenRect.left - fantasyRect.right, closeTo(7.0, 0.5));
  });
}
