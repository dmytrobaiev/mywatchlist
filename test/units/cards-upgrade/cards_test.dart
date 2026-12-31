import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/animegridcard.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/contentlistwidget.dart';

import '../../helpers/pump_app.dart';

Anime _anime({
  String? status,
  String? startDate,
  Broadcast? broadcast,
  int? episodes = 12,
  String? mediaType = 'tv',
  MyListStatus? mine,
  double score = 9.04,
  int members = 252000,
}) =>
    Anime(
      id: 1,
      title: 'Frieren',
      imageUrl: '',
      score: score,
      members: members,
      numEpisodes: episodes,
      status: status,
      startDate: startDate,
      broadcast: broadcast,
      mediaType: mediaType,
      myListStatus: mine,
    );

MyListStatus _mine(String status, {int score = 0, int watched = 0}) => MyListStatus(
      status: status,
      score: score,
      numEpisodesWatched: watched,
      isRewatching: false,
      updatedAt: '',
    );

void main() {
  setUpAll(() => S.load(const Locale('en')));

  group('resolveCardEntry', () {
    test('cache wins over the node, a removal hides the node entry', () {
      SharedPreferences.setMockInitialValues({});
      ListStatusCache.instance.resetForTest();
      final anime = _anime(mine: _mine('watching', score: 7, watched: 3));
      expect(resolveCardEntry(node: anime, category: 'anime')!.progress, 3);
      final cached = resolveCardEntry(
        node: anime,
        category: 'anime',
        cached: const CachedListStatus(status: 'completed', score: 9, progress: 12),
      )!;
      expect(cached.status, 'completed');
      expect(resolveCardEntry(node: anime, category: 'anime', deleted: true), isNull);
      expect(resolveCardEntry(node: _anime(), category: 'anime'), isNull);
      // Session removal tombstone hides stale node.myListStatus globally.
      ListStatusCache.instance.remove(anime.id, category: 'anime');
      expect(resolveCardEntry(node: anime, category: 'anime'), isNull);
      ListStatusCache.instance.resetForTest();
    });
  });

  test('progressFraction', () {
    expect(progressFraction(3, 12), 0.25);
    expect(progressFraction(20, 12), 1);
    expect(progressFraction(3, 0), isNull);
    expect(progressFraction(null, 12), isNull);
  });

  test('NodeStatusValue translates and colours', () async {
    final v = NodeStatusValue.fromString('plan_to_watch');
    expect(v.status, 'PTW');
    expect(v.fullLabel, 'Plan to watch');
    expect(v.color, isNotNull);
    await S.load(const Locale('fr', 'FR'));
    expect(NodeStatusValue.fromString('completed').status, 'FIN');
    expect(NodeStatusValue.fromString('nonsense').status, isNull);
    await S.load(const Locale('en'));
  });

  testWidgets('compact card shows the score and members as separate texts', (tester) async {
    ListStatusCache.instance = ListStatusCache();
    await pumpInApp(
      tester,
      SizedBox(
        width: 140,
        height: 200,
        child: AnimeGridCard(
          node: _anime(),
          displaySubType: DisplaySubType.compact,
          gridHeight: 200,
        ),
      ),
    );
    expect(find.text('9.04'), findsOneWidget);
    expect(find.text('252K'), findsOneWidget);
    expect(find.text('Frieren'), findsOneWidget);
    expect(find.byType(Opacity), findsNothing);
  });

  testWidgets('status badge follows the list status cache', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cache = ListStatusCache.instance = ListStatusCache();
    cache.put(1, const CachedListStatus(status: 'watching', score: 8, progress: 2));
    await pumpInApp(
      tester,
      SizedBox(
        width: 140,
        height: 220,
        child: AnimeGridCard(
          node: _anime(),
          showCardBar: true,
          displaySubType: DisplaySubType.comfortable,
          gridHeight: 220,
        ),
      ),
    );
    expect(find.text('CW'), findsOneWidget);
    cache.put(1, const CachedListStatus(status: 'completed', score: 8, progress: 12));
    await tester.pump();
    expect(find.text('CMP'), findsOneWidget);
    expect(find.text('CW'), findsNothing);
    // Let the cache's delayed save fire before the test ends.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('right-to-left: badge texts stay whole', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: SizedBox(
            width: 140,
            height: 200,
            child: AnimeGridCard(
              node: _anime(),
              displaySubType: DisplaySubType.compact,
              gridHeight: 200,
            ),
          ),
        ),
      ),
    ));
    expect(find.text('9.04'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact card shows dash when score is unknown', (tester) async {
    ListStatusCache.instance = ListStatusCache();
    await pumpInApp(
      tester,
      SizedBox(
        width: 140,
        height: 200,
        child: AnimeGridCard(
          node: _anime(score: 0, members: 1200),
          displaySubType: DisplaySubType.compact,
          gridHeight: 200,
        ),
      ),
    );
    expect(find.text('-'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);
  });

  testWidgets('empty row is translated', (tester) async {
    await pumpInApp(tester, const ContentListWidget(category: 'manga', items: []));
    expect(find.text('No manga available'), findsOneWidget);
  });
}
