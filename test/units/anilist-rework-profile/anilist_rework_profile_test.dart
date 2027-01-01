import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_profile_service.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_header.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_tabs.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

// Fakes only: every AniList answer is built here, nothing reaches AniList.

AnilistGraphql _client(List<String> queries, Map<String, dynamic> Function(String q) answer) =>
    AnilistGraphql(
      sender: (body, {required auth}) async {
        final q = (jsonDecode(body) as Map)['query'] as String;
        queries.add(q);
        return http.Response(jsonEncode({'data': answer(q)}), 200);
      },
      mutationSender: (body, {required auth}) async => throw StateError('read only'),
    );

void main() {
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting('en');
    await S.load(const Locale('en'));
  });

  group('no MyAnimeList code in the AniList profile', () {
    test('the owned files import nothing of MAL, Simkl, Kitsu or Jikan', () {
      final files = [
        File('lib/widgets/Anilist/anilist_profile_view.dart'),
        File('lib/pages/Anilist/anilist_user_profile_page.dart'),
        File('lib/pages/Anilist/anilist_other_list_page.dart'),
        File('lib/services/api/Anilist/anilist_profile_service.dart'),
        File('lib/services/api/Anilist/anilist_follow_service.dart'),
        ...Directory('lib/widgets/Anilist/profile').listSync().whereType<File>(),
      ];
      final banned = RegExp(
          r"import 'package:mywatchlist/(screens/user_profile|widgets/user/profile|"
          r'[^\x27]*/MAL/|[^\x27]*/Simkl/|[^\x27]*/SimKl/|[^\x27]*/Kitsu/|[^\x27]*/Jikan/|'
          r"services/api/mwl_api|services/profile/shared_banner)");
      for (final f in files) {
        expect(banned.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
      }
    });
  });

  group('service', () {
    test('one profile request carries every Stats number and distribution', () async {
      final queries = <String>[];
      final service = AnilistProfileService(
        client: _client(queries, (q) => {'User': {'id': 3, 'name': 'bob', 'bannerImage': 'b'}}),
        signedIn: false,
      );
      final p = await service.load(username: 'bob');
      expect(queries, hasLength(1));
      for (final part in ['lengths', 'releaseYears', 'startYears', 'countries', 'formats',
          'standardDeviation', 'bannerImage', 'donatorBadge']) {
        expect(queries.single, contains(part));
      }
      expect(p.bannerUrl, 'b');
      // Kept: coming back costs no request.
      await service.load(username: 'bob');
      expect(queries, hasLength(1));
    });

    test('a missing user is AnilistUserNotFound', () async {
      final service =
          AnilistProfileService(client: _client([], (q) => {'User': null}), signedIn: false);
      expect(() => service.load(username: 'nobody'), throwsA(isA<AnilistUserNotFound>()));
    });

    test('the ranked statistics come in one request per category and are kept', () async {
      final queries = <String>[];
      final service = AnilistProfileService(
        client: _client(queries, (q) => {
              'User': {
                'statistics': {
                  q.contains('manga {') ? 'manga' : 'anime': {
                    'tags': [
                      {'tag': {'id': 4, 'name': 'Isekai'}, 'count': 9, 'mediaIds': [1]},
                    ],
                    'studios': [
                      {'studio': {'id': 11, 'name': 'Bones'}, 'count': 2, 'minutesWatched': 90},
                    ],
                  },
                },
              },
            }),
        signedIn: false,
      );
      final a = await service.loadStatsExtras('bob', 'anime');
      await service.loadStatsExtras('bob', 'anime');
      expect(queries, hasLength(1));
      expect(queries.single, contains('voiceActors'));
      expect(a[AnilistStatsPart.tags].single.name, 'Isekai');
      expect(a[AnilistStatsPart.studios].single.minutes, 90);

      await service.loadStatsExtras('bob', 'manga');
      expect(queries, hasLength(2));
      expect(queries.last, isNot(contains('voiceActors')));
      expect(queries.last, contains('chaptersRead'));
    });

    test('status amounts fold repeating into current', () {
      final p = AnilistProfileService.parseProfile({
        'id': 1,
        'name': 'm',
        'statistics': {
          'manga': {
            'count': 3,
            'chaptersRead': 50,
            'volumesRead': 4,
            'statuses': [
              {'status': 'CURRENT', 'count': 1, 'chaptersRead': 10},
              {'status': 'REPEATING', 'count': 1, 'chaptersRead': 20},
              {'status': 'PLANNING', 'count': 1, 'chaptersRead': 7},
            ],
          },
        },
      });
      expect(p.manga.list.statusCounts, [2, 0, 0, 0, 1]);
      expect(p.manga.statusAmounts, [30, 0, 0, 0, 7]);
      expect(p.manga.plannedAmount, 7);
      expect(p.manga.list.volumes, 4);
      expect(p.manga.list.days, isNull);
    });
  });

  group('header', () {
    Future<void> pump(WidgetTester tester, AnilistProfile profile, {required bool isSelf}) async {
      SharedPreferences.setMockInitialValues({});
      final bloc = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
      addTearDown(bloc.close);
      await tester.pumpWidget(BlocProvider.value(
        value: bloc,
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.delegate.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              height: AnilistProfileHeader.bandHeight(isSelf: isSelf),
              child: AnilistProfileHeader(
                profile: profile,
                isSelf: isSelf,
                social: const AnilistHeaderSocial(followers: 12, following: 3),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('the own header has counts and the join date, no buttons', (tester) async {
      await pump(
        tester,
        AnilistProfile(
          data: AnilistProfileUser(id: 1, username: 'me', joined: DateTime.utc(2020, 3, 5)),
          donatorBadge: 'Thanks',
        ),
        isSelf: true,
      );
      expect(find.text('me'), findsOneWidget);
      expect(find.text('Thanks'), findsOneWidget);
      expect(find.textContaining('2020'), findsOneWidget);
      expect(find.textContaining('12', findRichText: true), findsOneWidget);
      expect(find.text(S.current.Alpp_Follow), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("another user's header has Follow and Message and fits its band",
        (tester) async {
      await pump(
        tester,
        const AnilistProfile(
          data: AnilistProfileUser(id: 2, username: 'a_rather_long_user_name_here'),
          donatorBadge: 'Donator',
          isFollower: true,
        ),
        isSelf: false,
      );
      expect(find.text(S.current.Alpp_Follow), findsOneWidget);
      expect(find.text(S.current.Alpp_Message), findsOneWidget);
      expect(find.text(S.current.Alpp_Follows_You), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('tabs: another user opens on the lists first, the own profile on Stats', () {
    expect(anilistProfileTabsFor(isSelf: false).first, AnilistProfileTab.lists);
    expect(anilistProfileTabsFor(isSelf: true).first, AnilistProfileTab.stats);
    expect(anilistProfileTabsFor(isSelf: true), hasLength(AnilistProfileTab.values.length));
  });
}
