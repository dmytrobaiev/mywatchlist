import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_forum_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_thread_tile.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_review_tile.dart';

import '../../helpers/no_network.dart';

Widget _app(Widget child) => MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      home: child,
    );

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
    await initializeDateFormatting('en');
  });

  test('the social screens import no MyAnimeList, Simkl, Kitsu or MAL forum code', () {
    final files = [
      ...Directory('lib/widgets/Anilist/social').listSync().whereType<File>(),
      ...Directory('lib/widgets/Anilist/notifications').listSync().whereType<File>(),
      ...Directory('lib/widgets/Anilist/calendar').listSync().whereType<File>(),
      for (final name in ['forum', 'thread', 'activity', 'review', 'notifications'])
        File('lib/pages/Anilist/anilist_${name}_page.dart'),
      File('lib/widgets/Anilist/anilist_thread_tile.dart'),
    ];
    final banned = RegExp(r"import 'package:mywatchlist/(widgets/MAL|screens/MAL|pages/MAL|user/MAL|services/api/MAL|services/api/Jikan|widgets/Simkl|widgets/Kitsu|widgets/forum/|widgets/home/)");
    for (final f in files) {
      expect(banned.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
  });

  testWidgets('a thread row reads like a MAL topic: title, category · author · date, replies', (tester) async {
    await tester.pumpWidget(_app(Scaffold(
      body: AnilistThreadTile(
        thread: AnilistThread(
          id: 1,
          title: 'Best of the season',
          author: 'Josh',
          replyCount: 12,
          viewCount: 300,
          likeCount: 4,
          sticky: true,
          locked: false,
          repliedAt: DateTime(2020, 3, 4),
          categories: const ['Anime'],
        ),
      ),
    )));
    expect(find.textContaining('Best of the season', findRichText: true), findsOneWidget);
    expect(find.text('12 replies'), findsOneWidget);
    expect(find.textContaining('Josh'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin_outlined), findsOneWidget);
  });

  testWidgets('a review card shows the reviewer, the score and the title', (tester) async {
    await tester.pumpWidget(_app(Scaffold(
      body: AnilistReviewTile(
        review: AnilistReview(
          id: 3,
          summary: 'A fine show',
          score: 80,
          rating: 3,
          ratingAmount: 4,
          user: const AnilistSocialUser(id: 1, name: 'Ann'),
          media: AnilistMediaRef.fromJson({
            'id': 5,
            'type': 'ANIME',
            'title': {'userPreferred': 'Frieren'},
          })!,
          createdAt: DateTime(2020, 1, 1),
        ),
      ),
    )));
    expect(find.text('Ann'), findsOneWidget);
    expect(find.text('A fine show'), findsOneWidget);
    expect(find.text('Frieren'), findsOneWidget);
    expect(find.text('80%'), findsOneWidget);
  });

  testWidgets('the forum is a pushed page with its own app bar, Forum and Activity tabs', (tester) async {
    final service = AnilistSocialService(
      client: AnilistGraphql(sender: (body, {required auth}) => Completer<http.Response>().future),
      signedIn: false,
    );
    await tester.pumpWidget(_app(AnilistForumPage(service: service)));
    await tester.pump();
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('AniList forum'), findsOneWidget);
    expect(find.text('Forum'), findsOneWidget);
    expect(find.text('Activity'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
  });
}
