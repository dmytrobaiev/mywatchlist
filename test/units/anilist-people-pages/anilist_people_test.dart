import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_character_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_staff_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_studio_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_actions.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_people_service.dart';
import 'package:mywatchlist/widgets/Anilist/people/anilist_people_ui.dart';
import 'package:mywatchlist/widgets/Anilist/people/anilist_person_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../anilist-rework-people/people_fake.dart';

AnilistPeopleService _service({
  bool signedIn = false,
  List<Map<String, dynamic>>? reads,
  List<Map<String, dynamic>>? writes,
}) =>
    fakePeopleService(signedIn: signedIn, reads: reads, writes: writes);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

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

  group('AnilistPeopleService', () {
    test('reads a character with partial birthday and spoiler names', () async {
      final c = await _service().character(1);
      expect(c.names.display, 'Spike Spiegel');
      expect(c.names.spoiler, ['Fearless']);
      expect(c.birthday, const AnilistFuzzyDate(month: 6, day: 26));
      expect(c.favourites, 1234);
    });

    test('reads appearances with their role and voice actors', () async {
      final reads = <Map<String, dynamic>>[];
      final page = await _service(reads: reads)
          .characterMedia(1, type: 'ANIME', onList: true);
      expect(page.items.single.role, 'MAIN');
      expect(page.items.single.voiceActors.single.name, 'Koichi Yamadera');
      expect(page.items.single.media.listStatus, 'COMPLETED');
      final vars = reads.single['variables'] as Map;
      expect(vars['onList'], true);
      expect(vars.containsKey('language'), isFalse, reason: 'every language, no filter');
      expect(reads.single['query'], isNot(contains('StaffLanguage')));
    });

    test('manga appearances ask for no voice actors', () async {
      final reads = <Map<String, dynamic>>[];
      await _service(reads: reads).characterMedia(1, type: 'MANGA');
      expect(reads.single['query'], isNot(contains('voiceActors')));
    });

    test('reads staff, voice roles and production roles', () async {
      final service = _service();
      final staff = await service.staff(95011);
      expect(staff.yearsActive, [1984]);
      expect(staff.death, isNull);
      expect(staff.occupations, ['Voice Actor']);
      final voice = await service.staffVoiceRoles(95011);
      expect(voice.hasNext, true);
      expect(voice.items.single.characters.single.name, 'Spike Spiegel');
      final roles = await service.staffRoles(95011);
      expect(roles.items.first.role, 'Director');
    });

    test('moves undated studio titles after the dated ones', () async {
      final page = await _service().studioMedia(1);
      expect(page.items.map((w) => w.media.id), [1, 2]);
    });

    test('toggles a favourite with the right argument', () async {
      final writes = <Map<String, dynamic>>[];
      await _service(writes: writes).toggleFavourite(AnilistFavouriteKind.staff, 8);
      expect(writes.single['query'], contains('staffId'));
      expect((writes.single['variables'] as Map)['id'], 8);
    });

    test('birthday and top loaders read the people', () async {
      final reads = <Map<String, dynamic>>[];
      final service = _service(reads: reads);
      final birthdays = await service.birthdayCharacters();
      expect(birthdays.items.single.name, 'Kuririn');
      expect(birthdays.items.single.favourites, 5000);
      expect(reads.last['query'], contains('isBirthday: true'));
      expect((await service.topStaff()).items.single.id, 8);
      expect(reads.last['query'], contains('staff('));
    });
  });

  test('formats partial dates', () {
    expect(formatAnilistFuzzyDate(const AnilistFuzzyDate(year: 1999)), '1999');
    expect(formatAnilistFuzzyDate(const AnilistFuzzyDate(month: 6, day: 26)), 'Jun 26');
    expect(formatAnilistFuzzyDate(const AnilistFuzzyDate(year: 1961, month: 6, day: 17)), 'Jun 17, 1961');
  });

  group('pages', () {
    testWidgets('character page shows info, hides spoiler names until tapped', (tester) async {
      await tester.pumpWidget(peopleApp(AnilistCharacterPage(characterId: 1, service: _service())));
      await _settle(tester);
      expect(find.text('Spike Spiegel'), findsWidgets);
      expect(find.text('Jun 26'), findsOneWidget);
      expect(find.text('Spike'), findsOneWidget);
      expect(find.text('Spike, Fearless'), findsNothing);
      await tester.tap(find.text('Show spoiler names'));
      await tester.pump();
      expect(find.text('Spike, Fearless'), findsOneWidget);
    });

    testWidgets('character page lists anime with role and voice actor', (tester) async {
      AnilistPersonPrefs.grid = false;
      await tester.pumpWidget(peopleApp(AnilistCharacterPage(characterId: 1, service: _service())));
      await _settle(tester);
      await tester.tap(find.text('Details'));
      await _settle(tester);
      expect(find.text('Cowboy Bebop'), findsOneWidget);
      expect(find.text('Main'), findsOneWidget);
      expect(find.text('Koichi Yamadera'), findsWidgets);
      expect(find.text('On my list'), findsNothing);
    });

    testWidgets('favourite heart toggles through ToggleFavourite when signed in', (tester) async {
      final writes = <Map<String, dynamic>>[];
      final service = _service(signedIn: true, writes: writes);
      await tester.pumpWidget(peopleApp(AnilistStaffPage(staffId: 95011, service: service)));
      await _settle(tester);
      expect(find.byIcon(Icons.favorite), findsWidgets);
      await tester.tap(find.byTooltip('Remove from favourites'));
      await _settle(tester);
      expect(writes, hasLength(1));
      expect(find.byTooltip('Add to favourites'), findsOneWidget);
    });

    testWidgets('signed out, the heart writes nothing', (tester) async {
      final writes = <Map<String, dynamic>>[];
      final service = _service(writes: writes);
      await tester.pumpWidget(peopleApp(AnilistStaffPage(staffId: 95011, service: service)));
      await _settle(tester);
      await tester.tap(find.byTooltip('Remove from favourites'));
      await _settle(tester);
      expect(writes, isEmpty);
    });

    testWidgets('staff page shows voiced characters and production roles', (tester) async {
      await tester.pumpWidget(peopleApp(AnilistStaffPage(staffId: 95011, service: _service())));
      await _settle(tester);
      expect(find.text('Sendai'), findsOneWidget);
      await tester.tap(find.text('Details'));
      await _settle(tester);
      expect(find.text('Spike Spiegel'), findsOneWidget);
      await tester.tap(find.text('Production credits').first);
      await _settle(tester);
      expect(find.text('Director, Script'), findsOneWidget);
    });

    testWidgets('studio page groups by year with undated last', (tester) async {
      // The title cards carry their status bar and title: a taller screen shows both years.
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(peopleApp(AnilistStudioPage(studioId: 4, service: _service())));
      await _settle(tester);
      expect(find.text('Sunrise'), findsWidgets);
      final year = tester.getTopLeft(find.text('1998')).dy;
      final tba = tester.getTopLeft(find.text('TBA')).dy;
      expect(year, lessThan(tba));
      expect(find.text('Main studio'), findsOneWidget);
    });
  });
}
