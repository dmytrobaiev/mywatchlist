import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_character_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_studio_page.dart';
import 'package:mywatchlist/screens/Anilist/person/anilist_full_cast_screen.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_people_service.dart';
import 'package:mywatchlist/widgets/Anilist/people/anilist_person_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import 'people_fake.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

AnilistPeopleMedia _m(int id, {int? year = 2000}) =>
    AnilistPeopleMedia(id: id, category: 'anime', title: 'T$id', year: year);

void main() {
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting('en');
    await S.load(const Locale('en'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AnilistPersonPrefs.grid = true;
  });

  group('AnilistDescription', () {
    test('takes the leading fact lines and keeps the text', () {
      final d = AnilistDescription.parse('<p><strong>Height:</strong> 185 cm<br>\n'
          "<strong>Status:</strong> <span class='markdown_spoiler'><span>Dead</span></span></p>\n"
          '<p>A bounty hunter.</p>');
      expect(d.facts, const [AnilistFact('Height', '185 cm'), AnilistFact('Status', 'Dead', spoiler: true)]);
      expect(d.body, '<p>A bounty hunter.</p>');
    });

    test('a paragraph mixing facts and text keeps the text', () {
      final d = AnilistDescription.parse('<p><b>Age:</b> 17<br>She is a student.</p>');
      expect(d.facts.single, const AnilistFact('Age', '17'));
      expect(d.body, '<p>She is a student.</p>');
    });

    test('text without facts is untouched, only facts leave no body', () {
      expect(AnilistDescription.parse('<p>Plain <strong>bold</strong> text.</p>').facts, isEmpty);
      expect(AnilistDescription.parse('<p>Plain <strong>bold</strong> text.</p>').body,
          '<p>Plain <strong>bold</strong> text.</p>');
      expect(AnilistDescription.parse('<p><strong>Height:</strong> 1 m</p>').body, isNull);
      expect(AnilistDescription.parse(null).facts, isEmpty);
    });

    test('plain text for sharing leaves spoilers out', () {
      expect(
        AnilistDescription.plainText("<p>Hi &amp; bye<br>x <span class='markdown_spoiler'><span>dies</span></span></p>"),
        'Hi & bye\nx',
      );
    });

    test('entities are decoded once', () {
      expect(AnilistDescription.plainText('<p>&amp;lt;b&amp;gt; &hellip; it&#8217;s</p>'), '&lt;b&gt; \u2026 it\u2019s');
    });
  });

  group('merges', () {
    test('staff credits join the roles of one title', () {
      final merged = AnilistStaffCredit.merge(
        [AnilistStaffCredit(media: _m(1), roles: const ['Director'])],
        AnilistStaffCredit.ofRoles([
          AnilistStaffRole(media: _m(1), role: 'Script'),
          AnilistStaffRole(media: _m(2), role: 'Music'),
          AnilistStaffRole(media: _m(1), role: 'Director'),
        ]),
      );
      expect(merged.map((c) => c.media.id), [1, 2]);
      expect(merged.first.roles, ['Director', 'Script']);
      expect(merged.last.roles, ['Music']);
    });

    test('crew rows join the roles of one person', () {
      const p = AnilistPersonRef(id: 3, name: 'A');
      final merged = AnilistPeopleService.mergeCrew(
        const [AnilistCrewMember(person: p, roles: ['Director'])],
        const [AnilistCrewMember(person: p, roles: ['Storyboard'])],
      );
      expect(merged.single.roles, ['Director', 'Storyboard']);
    });
  });

  group('service', () {
    test('each page first screen is one request', () async {
      final reads = <Map<String, dynamic>>[];
      final service = fakePeopleService(reads: reads);
      final c = await service.characterPage(1);
      expect(c.anime.items.single.voiceActors.single.id, 95011);
      expect(c.manga.items.single.role, 'SUPPORTING');
      expect(c.detail.description.facts.first.value, '185 cm');
      final s = await service.staffPage(95011);
      expect(s.voiceRoles.items, hasLength(1));
      expect(s.staffRoles.items, hasLength(2));
      final st = await service.studioPage(4);
      expect(st.works.items.map((w) => w.media.id), [1, 2]);
      expect(reads, hasLength(3));
    });

    test('full cast and staff of a title', () async {
      final reads = <Map<String, dynamic>>[];
      final service = fakePeopleService(reads: reads);
      final cast = await service.mediaCharacters(1);
      expect(cast.items.single.character.favourites, 40000);
      expect((reads.last['variables'] as Map).containsKey('language'), isFalse);
      expect(reads.last['query'] as String, isNot(contains('StaffLanguage')));
      final crew = await service.mediaStaff(1);
      expect(crew.items.map((c) => c.roles), [
        ['Director', 'Sound Director'],
        ['Original Creator'],
      ]);
    });

    test('studio "other studios" asks isMain false, production filters the type', () async {
      final reads = <Map<String, dynamic>>[];
      final service = fakePeopleService(reads: reads);
      await service.studioMedia(4, isMain: false);
      expect((reads.last['variables'] as Map)['isMain'], false);
      await service.staffRoles(95011, type: 'MANGA');
      expect((reads.last['variables'] as Map)['type'], 'MANGA');
    });
  });

  group('screens', () {
    testWidgets('character facts: height shown, spoiler value behind a tap', (tester) async {
      await tester.pumpWidget(peopleApp(AnilistCharacterPage(characterId: 1, service: fakePeopleService())));
      await _settle(tester);
      expect(find.text('185 cm'), findsOneWidget);
      expect(find.text('Unknown'), findsNothing);
      await tester.ensureVisible(find.text('Show Spoiler'));
      await tester.pump();
      await tester.tap(find.text('Show Spoiler'));
      await tester.pump();
      expect(find.text('Unknown'), findsOneWidget);
      expect(find.text('A bounty hunter.', findRichText: true), findsOneWidget);
    });

    testWidgets('character details switch anime and manga', (tester) async {
      await tester.pumpWidget(peopleApp(AnilistCharacterPage(characterId: 1, service: fakePeopleService())));
      await _settle(tester);
      await tester.tap(find.text('Details'));
      await _settle(tester);
      expect(find.text('Voice actors'), findsOneWidget);
      expect(find.text('Cowboy Bebop'), findsOneWidget);
      await tester.tap(find.text('Manga'));
      await _settle(tester);
      expect(find.text('Shooting Star Bebop'), findsOneWidget);
      expect(find.text('Voice actors'), findsNothing);
    });

    testWidgets('studio "Other studios" reloads with isMain false', (tester) async {
      final reads = <Map<String, dynamic>>[];
      await tester.pumpWidget(
          peopleApp(AnilistStudioPage(studioId: 4, service: fakePeopleService(reads: reads, signedIn: true))));
      await _settle(tester);
      expect(find.text('On my list'), findsOneWidget);
      await tester.tap(find.text('Other studios'));
      await _settle(tester);
      expect((reads.last['variables'] as Map)['isMain'], false);
    });

    testWidgets('full cast lists characters then staff', (tester) async {
      final detail = AnilistMediaDetailService(
        client: AnilistGraphql(
          sender: (body, {required auth}) async => http.Response(
            jsonEncode({'data': peopleAnswer(jsonDecode(body) as Map<String, dynamic>)}),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
        signedIn: false,
      );
      await tester.pumpWidget(peopleApp(AnilistFullCastScreen(mediaId: 1, title: 'Cowboy Bebop', service: detail)));
      await _settle(tester);
      expect(find.text('Spike Spiegel'), findsOneWidget);
      expect(find.text('Koichi Yamadera'), findsOneWidget);
      await tester.tap(find.text('Staff'));
      await _settle(tester);
      expect(find.text('Director, Sound Director'), findsOneWidget);
      expect(find.text('Hajime Yatate'), findsOneWidget);
    });
  });
}
