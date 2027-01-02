import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/seasonal/seasonal_data.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/MAL/home/animegridcard.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _malNode({String? nsfw}) => {
      'id': 16498,
      'title': 'Shingeki no Kyojin',
      'alternative_titles': {
        'synonyms': ['AoT'],
        'en': 'Attack on Titan',
        'ja': '進撃の巨人',
      },
      'mean': 8.55,
      'num_list_users': 4000000,
      'num_episodes': 25,
      if (nsfw != null) 'nsfw': nsfw,
    };

Future<PreferencesBloc> _prefs(TitleLang lang) async {
  SharedPreferences.setMockInitialValues({});
  final bloc = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
  bloc.add(GeneralPreferencesChanged((p) => p.copyWith(preferredTitle: lang)));
  await Future<void>.delayed(const Duration(milliseconds: 20));
  return bloc;
}

Future<void> _pumpCard(WidgetTester tester, PreferencesBloc bloc, Anime node,
    {String category = 'anime', DisplaySubType type = DisplaySubType.comfortable, bool bar = false}) {
  return tester.pumpWidget(BlocProvider.value(
    value: bloc,
    child: MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 140,
            height: 240,
            child: AnimeGridCard(
                node: node, category: category, displaySubType: type, gridHeight: 240, showCardBar: bar),
          ),
        ),
      ),
    ),
  ));
}

void main() {
  setUpAll(() => S.load(const Locale('en')));
  setUp(() => ListStatusCache.instance = ListStatusCache());

  group('Anime model', () {
    test('reads MAL alternative titles and chapters, and keeps them through toJson', () {
      final node = Anime.fromMAlJson({..._malNode(), 'num_chapters': 139});
      expect(node.alternativeTitles?.en, 'Attack on Titan');
      expect(node.alternativeTitles?.ja, '進撃の巨人');
      expect(node.numChapters, 139);
      final again = Anime.fromMAlJson(node.toJson());
      expect(again.alternativeTitles?.en, 'Attack on Titan');
      expect(again.numChapters, 139);
    });

    test('picks the title of the preferred language, else the main title', () {
      final node = Anime.fromMAlJson(_malNode());
      expect(node.preferredTitle(TitleLang.en), 'Attack on Titan');
      expect(node.preferredTitle(TitleLang.ja), '進撃の巨人');
      expect(node.preferredTitle(TitleLang.ro), 'Shingeki no Kyojin');
      final bare = Anime.fromMAlJson({..._malNode(), 'alternative_titles': {'en': ''}});
      expect(bare.preferredTitle(TitleLang.en), 'Shingeki no Kyojin');
    });

    test('reads Jikan English and Japanese titles, chapters and favourites', () {
      final node = Anime.fromJikanJson({
        'mal_id': 2,
        'title': 'Berserk',
        'titles': [
          {'type': 'Default', 'title': 'Berserk'},
          {'type': 'Japanese', 'title': 'ベルセルク'},
        ],
        'title_english': 'Berserk (EN)',
        'chapters': 380,
        'favorites': 120000,
      });
      expect(node.preferredTitle(TitleLang.en), 'Berserk (EN)');
      expect(node.preferredTitle(TitleLang.ja), 'ベルセルク');
      expect(node.numChapters, 380);
      expect(node.favorites, 120000);
    });

    test('a manga counts its chapters, an anime its episodes', () {
      final manga = Anime.fromMAlJson({..._malNode(), 'num_chapters': 139});
      expect(manga.totalUnits(manga: true), 139);
      expect(manga.totalUnits(manga: false), 25);
    });

    test('list entries take the preferred title and the manga chapters', () async {
      await _prefs(TitleLang.en);
      final manga = Anime.fromMAlJson({..._malNode(), 'num_chapters': 139});
      final entry = entryFromAnime(manga, category: 'manga');
      expect(entry.title, 'Attack on Titan');
      expect(entry.total, 139);
    });
  });

  group('AnimeGridCard', () {
    testWidgets('shows the preferred title and follows the setting', (tester) async {
      final bloc = (await tester.runAsync(() => _prefs(TitleLang.en)))!;
      await _pumpCard(tester, bloc, Anime.fromMAlJson(_malNode()));
      expect(find.text('Attack on Titan'), findsOneWidget);

      await tester.runAsync(() async {
        bloc.add(GeneralPreferencesChanged((p) => p.copyWith(preferredTitle: TitleLang.ja)));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();
      expect(find.text('進撃の巨人'), findsOneWidget);

      await tester.runAsync(() async {
        bloc.add(GeneralPreferencesChanged((p) => p.copyWith(preferredTitle: TitleLang.ro)));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();
      expect(find.text('Shingeki no Kyojin'), findsOneWidget);
    });

    testWidgets('a manga card draws its chapter progress', (tester) async {
      final bloc = (await tester.runAsync(() => _prefs(TitleLang.ro)))!;
      ListStatusCache.instance.put(13, const CachedListStatus(status: 'reading', score: 0, progress: 70), category: 'manga');
      final manga = Anime.fromMAlJson({..._malNode(), 'id': 13, 'num_chapters': 139});
      await _pumpCard(tester, bloc, manga, category: 'manga', type: DisplaySubType.compact, bar: true);
      final bars = find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_ProgressPainter');
      expect(bars, findsOneWidget);
      // The status cache saves its change after a short delay.
      await tester.pump(const Duration(seconds: 10));
    });
  });
}
