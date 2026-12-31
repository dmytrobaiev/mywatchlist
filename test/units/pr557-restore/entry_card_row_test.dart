import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/relations/entry_card_row.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart' show EntryGridCard;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async => S.load(const Locale('en')));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('draws one Related-style card per title, duplicates once, at the Related width',
      (tester) async {
    Anime anime(int id, String title) =>
        Anime(id: id, title: title, imageUrl: '', score: 8.5, members: 1000, mediaType: 'tv');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AnimeEntryCardRow(
          items: [anime(1, 'Violet Evergarden'), anime(2, 'Fumetsu no Anata e'), anime(1, 'Violet Evergarden')],
          category: 'anime',
          horizPadding: 16,
        ),
      ),
    ));
    await tester.pump();
    expect(find.byType(EntryGridCard), findsNWidgets(2));
    expect(tester.getSize(find.byType(EntryGridCard).first).width, AnimeEntryCardRow.cardWidth);
  });
}
