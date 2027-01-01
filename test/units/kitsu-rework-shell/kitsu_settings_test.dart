import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_account_settings_page.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_app_settings_page.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_settings_search_screen.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_account_settings_service.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuRatingSystem;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/theme/theme_bloc.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/settings/kitsu_settings_tiles.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

const _account = {
  'id': 'a7',
  'titleLanguagePreference': 'CANONICAL',
  'ratingSystem': 'REGULAR',
  'sfwFilterPreference': 'SFW',
  'profile': {'id': '7', 'name': 'me', 'slug': 'me'},
};

/// Kitsu: `currentAccount`, the `account.update` mutation and `/notification-settings`.
class _FakeKitsu {
  final List<http.Request> requests = [];
  Map<String, dynamic> account = Map.of(_account);

  late final MockClient client = MockClient((r) async {
    requests.add(r);
    const json = {'content-type': 'application/json'};
    if (r.url.path.endsWith('/graphql')) {
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      if ('${body['query']}'.startsWith('mutation')) {
        final input = (body['variables'] as Map)['input'] as Map;
        if (input['ratingSystem'] != null) account['ratingSystem'] = input['ratingSystem'];
        return http.Response(
            jsonEncode({
              'data': {
                'account': {
                  'update': {'errors': <Object>[], 'result': account},
                },
              },
            }),
            200,
            headers: json);
      }
      return http.Response(jsonEncode({'data': {'currentAccount': account}}), 200, headers: json);
    }
    if (r.method == 'PATCH') {
      final data = (jsonDecode(r.body) as Map)['data'] as Map;
      return http.Response(
          jsonEncode({
            'data': {
              'id': data['id'],
              'type': 'notificationSettings',
              'attributes': {'settingType': 'likes', 'emailEnabled': true, 'webEnabled': false, 'mobileEnabled': false},
            },
          }),
          200,
          headers: json);
    }
    return http.Response(
        jsonEncode({
          'data': [
            {
              'id': '2',
              'type': 'notificationSettings',
              'attributes': {'settingType': 'likes', 'emailEnabled': false, 'webEnabled': false, 'mobileEnabled': false},
            },
            {
              'id': '1',
              'type': 'notificationSettings',
              'attributes': {'settingType': 'mentions', 'emailEnabled': false, 'webEnabled': true, 'mobileEnabled': true},
            },
          ],
        }),
        200,
        headers: json);
  });

  Future<http.Response?> _auth(Future<http.Response> Function(http.Client, String) send, {bool? idempotent}) =>
      send(client, 'tok');

  late final KitsuGraphql gql = KitsuGraphql(client: client, auth: _auth);
  late final KitsuViewer viewer = KitsuViewer(graphql: gql, owner: () => 'me');

  KitsuAccountSettingsService service() => KitsuAccountSettingsService(
        graphql: gql,
        http: KitsuHttp(auth: _auth, publicClient: client),
        viewer: viewer,
        cache: KitsuMemoryCache(),
      );
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the display settings come from the shared account read and change with one mutation', () async {
    final kitsu = _FakeKitsu();
    final service = kitsu.service();
    final before = await service.load();
    expect(before.titleLanguage, KitsuTitleLanguage.canonical);
    expect(before.ratingSystem, KitsuRatingSystem.regular);
    expect(before.sfwFilter, KitsuSfwFilter.sfw);
    expect(kitsu.requests, hasLength(1));
    await service.load();
    expect(kitsu.requests, hasLength(1), reason: 'the account read is shared and kept');

    final after = await service.update(ratingSystem: KitsuRatingSystem.advanced);
    expect(after.ratingSystem, KitsuRatingSystem.advanced);
    expect(kitsu.requests, hasLength(2));
    final sent = jsonDecode(kitsu.requests.last.body) as Map<String, dynamic>;
    expect('${sent['query']}', contains('account { update(input: \$input)'));
    expect(sent['variables'], {
      'input': {'ratingSystem': 'ADVANCED'},
    });
    expect(kitsu.viewer.current()?.ratingSystem, KitsuRatingSystem.advanced,
        reason: 'every page reads the saved value, with no new request');
    await service.load();
    expect(kitsu.requests, hasLength(2));
  });

  test('the notification settings are read once and each switch is one PATCH', () async {
    final kitsu = _FakeKitsu();
    final service = kitsu.service();
    final list = await service.notificationSettings();
    expect([for (final s in list) s.type], [KitsuNotificationType.mentions, KitsuNotificationType.likes]);
    final reads = kitsu.requests.length;
    await service.notificationSettings();
    expect(kitsu.requests, hasLength(reads), reason: 'kept an hour');
    final get = kitsu.requests.last;
    expect(get.url.path, '/api/edge/notification-settings');
    expect(get.url.queryParameters['filter[userId]'], '7');

    final saved = await service.setNotification(list[1], KitsuNotificationChannel.email, true);
    expect(saved.email, isTrue);
    final patch = kitsu.requests.last;
    expect(patch.method, 'PATCH');
    expect(patch.url.path, '/api/edge/notification-settings/2');
    expect((jsonDecode(patch.body) as Map)['data']['attributes'], {'emailEnabled': true});
    final again = await service.notificationSettings();
    expect(again[1].email, isTrue);
    expect(kitsu.requests, hasLength(reads + 1), reason: 'the kept list follows the change');
  });

  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final prefs = await tester.runAsync(SharedPreferences.getInstance) as SharedPreferences;
    final theme = ThemeBloc(prefs: prefs, readDynamicAccent: () async => null, syncSystemBars: false);
    final preferences = PreferencesBloc(store: PreferencesStore(prefs));
    addTearDown(theme.close);
    addTearDown(preferences.close);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => AccountBloc()),
        BlocProvider.value(value: theme),
        BlocProvider.value(value: preferences),
      ],
      child: MaterialApp(localizationsDelegates: const [S.delegate], home: page),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the hub shows its groups and one tile per page, the Kitsu home settings included', (tester) async {
    await pumpPage(tester, const KitsuAppSettingsPage());
    expect(find.byKey(const ValueKey('kitsu-settings-search')), findsOneWidget);
    for (final header in ['Account', 'On Kitsu', 'Kitsu', 'Appearance', 'Content', 'Data and storage', 'Information']) {
      final found = find.widgetWithText(KitsuSettingsHeader, header);
      await tester.scrollUntilVisible(found, 200);
      expect(found, findsOneWidget, reason: header);
    }
    await tester.dragUntilVisible(
        find.byKey(const ValueKey('kitsu-account')), find.byType(CustomScrollView), const Offset(0, 300));
    for (final part in KitsuSettingsPart.values) {
      expect(find.byKey(ValueKey('kitsu-settings-${part.name}')), findsOneWidget, reason: part.name);
    }
    expect(find.byKey(const ValueKey('kitsu-settings-web')), findsOneWidget);
    expect(find.byKey(const ValueKey('kitsu-preferences')), findsOneWidget);
    expect(KitsuAppSettingsPage.showHomeSettings, isTrue);
    expect(find.byKey(const ValueKey('kitsu-home-settings')), findsOneWidget);
  });

  testWidgets('the account page shows what Kitsu has and saves a pick', (tester) async {
    final kitsu = _FakeKitsu();
    await pumpPage(
        tester, KitsuAccountSettingsPage(part: KitsuSettingsPart.account, service: kitsu.service(), signedIn: true));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Most common title'), findsOneWidget);
    expect(find.text('Regular (5 stars, half stars)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kitsu-rating-system')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Advanced (1 to 10, half points)'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Advanced (1 to 10, half points)'), findsOneWidget);
    expect(kitsu.requests.where((r) => r.body.contains('mutation')), hasLength(1));
  });

  test('the settings search finds the Kitsu options and never a MyAnimeList-only page', () {
    final rating = searchKitsuSettings('rating system');
    expect(rating.any((h) => h.target == KitsuSettingsTarget.kitsuPart && h.part == KitsuSettingsPart.account),
        isTrue);
    final start = searchKitsuSettings('start');
    expect(start.any((h) => h.target == KitsuSettingsTarget.preferences), isTrue);
    expect(searchKitsuSettings('home').where((h) => h.target == KitsuSettingsTarget.home), isNotEmpty,
        reason: "Kitsu's own home settings");
    const malOnly = {
      SettingsSection.animeManga,
      SettingsSection.dub,
      SettingsSection.dataSources,
      SettingsSection.userPreferences,
    };
    expect(KitsuAppSettingsPage.appSections.where(malOnly.contains), isEmpty);
  });
}
