import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_search_page.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_person_routes.dart';
import 'package:mywatchlist/screens/Kitsu/relations/kitsu_relations_routes.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuGraphql, KitsuMediaKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_people_service.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart' show KitsuMedia;
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';

import '../../helpers/no_network.dart';

/// The entry points the other Kitsu units build on keep these exact signatures.
void main() {
  setUpAll(forbidNetwork);

  test('signatures', () {
    final Future<void> Function(BuildContext, {required String mediaId, required String kind, required String title, bool graph})
        watchOrder = openKitsuWatchOrder;
    final List<Future<void> Function(BuildContext, String)> people = [
      openKitsuCharacter,
      openKitsuPerson,
      openKitsuCompany,
    ];
    final Future<void> Function(BuildContext, KitsuMedia) media = openKitsuMedia;
    final Future<void> Function(BuildContext,
        {required KitsuMediaKind kind, String? id, String? slug, String? title, String? posterUrl}) title = openKitsuTitle;
    expect([watchOrder, ...people, media, title], hasLength(6));
    const page = KitsuSearchPage();
    expect(page, isA<StatelessWidget>());
  });

  testWidgets('the search page is the Kitsu search', (tester) async {
    await S.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale('en'),
      home: const KitsuSearchPage(),
    ));
    expect(find.byType(KitsuSearchView), findsOneWidget);
  });

  testWidgets('the people entry points open a page', (tester) async {
    // A fake Kitsu that fails: the page opens on its error state, nothing leaves the test.
    KitsuPeopleService.instance = KitsuPeopleService(
      graphql: KitsuGraphql(client: MockClient((_) async => http.Response('{}', 500))),
      signedIn: () => false,
    );
    addTearDown(() => KitsuPeopleService.instance = KitsuPeopleService());
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(onPressed: () => openKitsuPerson(context, '1'), child: const Text('go')),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
  });
}
