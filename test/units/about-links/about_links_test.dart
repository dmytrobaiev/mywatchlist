import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/settings/views/about_settings.dart';
import 'package:mywatchlist/ui/core/utils/web_launcher.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final opened = <(Uri, bool)>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
        appName: 'MyWatchList',
        packageName: 'x',
        version: '2026.12.1',
        buildNumber: '1',
        buildSignature: '');
    await S.load(const Locale('en'));
    opened.clear();
    WebLauncher.opener = (uri, {barColor, onBarColor, external = false}) async {
      opened.add((uri, external));
      return true;
    };
  });
  tearDown(() => WebLauncher.opener = defaultUrlOpener);

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      supportedLocales: S.delegate.supportedLocales,
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: AboutSettingsPage(
          releases: ReleaseService(client: MockClient((_) async => http.Response('', 404)))),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the website and Discord buttons open outside the app',
      (tester) async {
    await pump(tester);
    // Logo buttons under the list, found by their tooltip (DailyAL's About).
    await tester.tap(find.byTooltip(S.current.Abt_Website));
    await tester.tap(find.byTooltip(S.current.Abt_Discord));
    await tester.pump();
    expect(opened, [
      (Uri.parse('https://mywatchlist.goddivor.dev'), true),
      (Uri.parse('https://discord.gg/5fzwYWYdS5'), true),
    ]);
  });

  testWidgets('Licenses credits TMDB, TheTVDB, Cinemeta and AnimeThemes', (tester) async {
    await pump(tester);
    await tester.tap(find.text(S.current.Licenses));
    await tester.pumpAndSettle();
    final packages = <String>{};
    await for (final entry in LicenseRegistry.licenses) {
      packages.addAll(entry.packages);
    }
    expect(packages, containsAll(['TMDB', 'TheTVDB', 'Cinemeta', 'AnimeThemes']));
  });
}
