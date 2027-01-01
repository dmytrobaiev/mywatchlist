import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_media_page.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_screen.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_section_prefs.dart';
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_titles_sections.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media_detail.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });

  setUp(() => KitsuSectionPrefs.instance.debugReset());

  FakeKitsu site({Map<String, dynamic>? anime}) => FakeKitsu(
        graphql: {'findAnimeBySlug': (_) => anime ?? animeAnswer(), 'findMangaBySlug': (_) => mangaAnswer()},
        rest: {'/anime/46474/characters': (_) => castDocument(), '/anime/46474': (_) => ratingsDocument()},
      );

  KitsuMediaPage anime(KitsuMediaDetailService service, {bool signedIn = false, FakeKitsu? fake}) => KitsuMediaPage(
        kind: KitsuMediaKind.anime,
        slug: 'sousou-no-frieren',
        title: 'Frieren',
        service: service,
        signedIn: signedIn,
        library: fake?.my,
        user: signedIn ? 'me' : null,
        statuses: ListStatusCache(),
      );

  testWidgets('opening a title sends one request; the histogram waits for its section', (tester) async {
    final fake = site();
    await pumpPage(tester, anime(fake.service()));
    expect(find.text('Sousou no Frieren'), findsWidgets);
    expect(find.text('89%'), findsOneWidget);
    expect(find.text('# 1'), findsOneWidget, reason: 'Kitsu rating rank');
    expect(find.text('Synopsis'), findsWidgets);
    expect(fake.count, 1, reason: 'one GraphQL request for the whole first screen');
    expect(fake.bodies.single, isNot(contains('myLibraryEntry')), reason: 'signed out');
    expect(fake.requests.every((r) => r.url.host == 'kitsu.app'), isTrue);
    expect(find.textContaining('MyAnimeList'), findsNothing);
    expect(find.textContaining('AniList'), findsNothing);

    // Scrolling down reads the characters with their voices (JSON:API: GraphQL's are empty)
    // when their section nears, then the histogram: once each.
    await tester.scrollUntilVisible(find.text('Community approval'), 400,
        scrollable: find.byType(Scrollable).first, maxScrolls: 60);
    await tester.pumpAndSettle();
    expect(fake.restCount, 2);
    expect(fake.graphqlCount, 1);
    expect(fake.requests.where((r) => r.url.path.endsWith('/anime/46474/characters')), hasLength(1));
  });

  testWidgets('reopening a title sends nothing', (tester) async {
    final fake = site();
    final service = fake.service();
    await pumpPage(tester, anime(service));
    expect(fake.count, 1);
    await tester.pumpWidget(const SizedBox());
    await pumpPage(tester, anime(service));
    expect(find.text('89%'), findsOneWidget);
    expect(fake.count, 1);
  });

  testWidgets('every section Kitsu has data for, in the tab bar, and none without data', (tester) async {
    final fake = site(anime: animeAnswer(edit: (root) => root['quotes'] = {'nodes': []}));
    await pumpPage(tester, anime(fake.service()), width: 2400, height: 9000);
    for (final label in [
      'Synopsis',
      'Media',
      'Related',
      'Episodes',
      'Characters',
      'Staff',
      'Reactions',
      'Stats',
      'Score Stats',
      'Posts',
      'More Info'
    ]) {
      expect(find.widgetWithText(Tab, label), findsOneWidget, reason: label);
    }
    expect(find.widgetWithText(Tab, 'Quotes'), findsNothing, reason: 'no quote');
    expect(find.widgetWithText(Tab, 'Chapters'), findsNothing);
    expect(find.text('Fantasy'), findsWidgets);
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Trailer'), findsOneWidget);
    expect(find.text("The Journey's End"), findsOneWidget);
    expect(find.text('Frieren'), findsWidgets);
    expect(find.text('Atsumi Tanezaki'), findsOneWidget);
    expect(find.text('Director'), findsOneWidget);
    expect(find.text('Rel_Watch_Order'), findsNothing);
    expect(find.text('Watch order'), findsOneWidget);
    expect(find.textContaining('View All ('), findsOneWidget);
    expect(find.text('TOHO animation'), findsOneWidget);
    expect(find.text('24 min'), findsOneWidget, reason: 'Kitsu lengths are seconds');
  });

  testWidgets('a title with no cast or staff hides those sections', (tester) async {
    final fake = site(anime: animeAnswer(edit: (root) {
      root['characters'] = {'nodes': []};
      root['staff'] = {'nodes': []};
    }));
    await pumpPage(tester, anime(fake.service()), width: 2400, height: 9000);
    expect(find.widgetWithText(Tab, 'Characters'), findsNothing);
    expect(find.widgetWithText(Tab, 'Staff'), findsNothing);
  });

  testWidgets('Related: View All opens every relation; a card opens its own page', (tester) async {
    final fake = site();
    fake.gqlRoutes['findAnimeById'] = (_) => animeAnswer(root: 'findAnimeById', edit: (root) {
          root['id'] = '49240';
          root['slug'] = 'sousou-no-frieren-season-2';
          root['titles'] = {'canonical': 'Sousou no Frieren 2nd Season'};
        });
    await pumpPage(tester, anime(fake.service()), width: 2400, height: 9000);
    await tester.tap(find.textContaining('View All ('));
    await tester.pumpAndSettle();
    expect(find.byType(KitsuRelationsScreen), findsOneWidget);
    expect(find.text('Sequel (1)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kitsu-related-grid-anime-49240')));
    await tester.pumpAndSettle();
    expect(find.byType(KitsuDetailScreen, skipOffstage: false), findsNWidgets(2));
    expect(fake.bodies.any((b) => b.contains('"key":"49240"')), isTrue);
  });

  testWidgets('the title language switch changes the title', (tester) async {
    final fake = site();
    await pumpPage(tester, anime(fake.service()));
    await tester.tap(find.byKey(const ValueKey('kitsu-lang-en')));
    await tester.pumpAndSettle();
    expect(find.text('Frieren: Beyond Journey’s End'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('kitsu-lang-jaJp')));
    await tester.pumpAndSettle();
    expect(find.text('葬送のフリーレン'), findsWidgets);
  });

  testWidgets('a manga shows chapters, no episodes', (tester) async {
    final fake = site();
    await pumpPage(
        tester,
        KitsuMediaPage(
            kind: KitsuMediaKind.manga, slug: 'sousou-no-frieren', service: fake.service(), signedIn: false),
        height: 9000);
    expect(find.widgetWithText(Tab, 'Chapters'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Episodes'), findsNothing);
    expect(find.text('Chapter 1'), findsWidgets);
    expect(fake.graphqlCount, 1);
  });

  testWidgets('signed in: the entry comes with the title, the favourite after it', (tester) async {
    final fake = site(
      anime: animeAnswer(edit: (root) => root['myLibraryEntry'] = {
            'id': '900',
            'status': 'CURRENT',
            'progress': 5,
            'rating': 16,
            'reconsumeCount': 0,
            'reconsuming': false,
            'private': false,
          }),
    );
    fake.restRoutes['/favorites'] = (_) => {'data': []};
    fake.restRoutes['/users'] = (_) => {
          'data': [
            {'id': '42', 'type': 'users', 'attributes': {'name': 'me'}}
          ]
        };
    final service = fake.service();
    await pumpPage(tester, anime(service, signedIn: true, fake: fake));
    expect(fake.bodies.first, contains('myLibraryEntry'));
    expect(fake.graphqlCount, 1, reason: 'no second read for the entry');
    expect(find.text('Currently watching'), findsOneWidget, reason: 'the library button');
    expect(find.text('5 / 28'), findsOneWidget, reason: 'the progress in the header');
    final before = fake.count;
    await tester.pumpWidget(const SizedBox());
    await pumpPage(tester, anime(service, signedIn: true, fake: fake));
    expect(fake.count, before, reason: 'reopening sends nothing, the entry and favourite are kept');
    expect(find.text('Currently watching'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
