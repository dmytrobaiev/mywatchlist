import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/relations/relations_summary_card.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart' show EntryGridCard;
import 'package:shared_preferences/shared_preferences.dart';

RelatedAnime _rel(int id, String title, String type) => RelatedAnime(
      animenode: Anime(id: id, title: title, imageUrl: '', score: 0, members: 0, mediaType: 'tv'),
      relationType: type,
      relationTypeFormatted: type,
    );

void main() {
  setUpAll(() async => S.load(const Locale('en')));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('MAL relations come first: no Tenrai request, no adaptation, in watching order',
      (tester) async {
    var tenraiAsked = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: RelationsSummaryCard(
            id: 1,
            category: 'anime',
            horizPadding: 16,
            fallbackRelated: [
              _rel(10, 'Character special', 'character'),
              _rel(11, 'The manga', 'adaptation'),
              _rel(12, 'Season 2', 'sequel'),
              _rel(13, 'Side story', 'side_story'),
              _rel(14, 'Season 0', 'prequel'),
            ],
            tenraiLoader: ({required malId, required category, bool forceRefresh = false}) async {
              tenraiAsked = true;
              return const [];
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tenraiAsked, isFalse);
    final titles = tester.widgetList<EntryGridCard>(find.byType(EntryGridCard)).map((c) => c.entry.title).toList();
    expect(titles, ['Season 0', 'Season 2', 'Side story', 'Character special']);
  });
}
