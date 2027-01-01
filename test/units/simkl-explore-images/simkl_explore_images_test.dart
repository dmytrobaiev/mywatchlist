import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/screens/explore/explore_widgets.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/widgets/Simkl/explore/simkl_explore_images.dart';
import 'package:mywatchlist/widgets/Simkl/explore/simkl_explore_sections.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => LanguageBloc.apply('en'));

  const folder = SimklExploreImages.folder;
  const formats = [SimklFormat.tv, SimklFormat.movies, SimklFormat.ovas, SimklFormat.onas];

  /// Genres left without a picture on purpose (the API lists no title, or only adult ones).
  const noPicture = {'yaoi', 'yuri'};

  group('SimklExploreImages', () {
    test('every file the lookups can return is bundled', () {
      expect(SimklExploreImages.allFiles, isNotEmpty);
      for (final path in SimklExploreImages.allFiles) {
        expect(File(path).existsSync(), isTrue, reason: path);
      }
    });

    test('every bundled picture is reachable from a card', () {
      final bundled = Directory(folder).listSync().whereType<File>().map((f) => f.path).where((p) => p.endsWith('.jpg'));
      expect(bundled.toSet(), SimklExploreImages.allFiles.toSet());
    });

    test('every ranking, genre and format card has a picture', () {
      for (final kind in SimklKind.values) {
        for (final sort in SimklGenreSort.values) {
          expect(SimklExploreImages.ranking(kind, sort), isNotNull, reason: '${kind.name} ${sort.name}');
        }
        for (final genre in simklGenresOf(kind).where((g) => g != 'all')) {
          final path = SimklExploreImages.genre(kind, genre);
          if (noPicture.contains(genre)) {
            expect(path, isNull, reason: genre);
          } else {
            expect(path, isNotNull, reason: '${kind.name} $genre');
          }
        }
      }
      for (final f in formats) {
        expect(SimklExploreImages.format(f), '$folder/format_anime_${f.api}.jpg');
      }
      expect(SimklExploreImages.format(SimklFormat.all), isNull);
    });

    test('paths follow the card names', () {
      expect(SimklExploreImages.ranking(SimklKind.tv, SimklGenreSort.popularMonth), '$folder/rank_tv_popular_month.jpg');
      expect(SimklExploreImages.ranking(SimklKind.movie, SimklGenreSort.releaseDate), '$folder/rank_movie_newest.jpg');
      expect(SimklExploreImages.genre(SimklKind.movie, 'science-fiction'), '$folder/genre_movie_science_fiction.jpg');
      expect(SimklExploreImages.genre(SimklKind.anime, 'unknown-genre'), isNull);
    });

    test('the pictures are JPEGs and stay small', () {
      var total = 0;
      for (final path in SimklExploreImages.allFiles) {
        final bytes = File(path).readAsBytesSync();
        total += bytes.length;
        expect(bytes.sublist(0, 2), [0xFF, 0xD8], reason: '$path is a JPEG');
      }
      expect(total, lessThan(6 * 1024 * 1024));
    });
  });

  group('Simkl Explore cards', () {
    Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ));

    List<String?> assetsOf(WidgetTester tester) =>
        tester.widgetList<ExplorePictureCard>(find.byType(ExplorePictureCard)).map((c) => c.asset).toList();

    testWidgets('the genres row shows picture cards', (tester) async {
      await pump(tester, const SimklGenresRow(kind: SimklKind.movie));
      final assets = assetsOf(tester);
      expect(assets, isNotEmpty);
      expect(assets.first, '$folder/genre_movie_action.jpg');
      expect(assets.every((a) => a != null), isTrue);
      expect(find.byType(Image), findsWidgets);
    });

    testWidgets('the rankings row of anime uses the ranking and format pictures', (tester) async {
      await pump(tester, const SimklRankingsRow(kind: SimklKind.anime));
      final assets = assetsOf(tester);
      expect(assets.first, '$folder/rank_anime_rank.jpg');
      // The row is lazy: scroll to the end to build the format cards.
      await tester.drag(find.byType(ListView), const Offset(-3000, 0));
      await tester.pump();
      expect(assetsOf(tester), contains('$folder/format_anime_onas.jpg'));
    });

    testWidgets('the formats row shows picture cards', (tester) async {
      await pump(tester, const SimklFormatsRow());
      expect(assetsOf(tester).first, '$folder/format_anime_tv.jpg');
    });

    testWidgets('a genre without picture keeps the tonal card', (tester) async {
      await pump(tester, const SimklGenresRow(kind: SimklKind.anime));
      await tester.drag(find.byType(ListView), const Offset(-20000, 0));
      await tester.pump();
      expect(find.byType(ExploreTile), findsWidgets);
    });
  });
}
