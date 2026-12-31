import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/settings/views/data_source_settings.dart';
import 'package:mywatchlist/data/services/api/jikan_source.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester tester, JikanSource source, {Locale locale = const Locale('en')}) async {
  await S.load(locale);
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    supportedLocales: S.delegate.supportedLocales,
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: DataSourceSettingsPage(source: source),
  ));
  await tester.pumpAndSettle();
}

void main() {
  late bool tenraiAnswers;
  late JikanSource source;
  final now = DateTime(2026, 10, 30, 12);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tenraiAnswers = false;
    source = JikanSource(probe: () async => tenraiAnswers, now: () => now);
    await source.start(await SharedPreferences.getInstance());
  });

  testWidgets('shows Jikan and session mute by default (and no Debug section)',
      (tester) async {
    await _pump(tester, source);
    expect(find.text(S.current.Dss_Title), findsWidgets);
    expect(find.text('Jikan'), findsOneWidget);
    expect(find.text(S.current.Dss_Muted_Next_Open), findsOneWidget);
    expect(find.text(S.current.Dss_Next_App_Open), findsOneWidget, reason: 'default duration');
    expect(find.text('Content API source'), findsNothing);
  });

  testWidgets('the duration sheet saves the choice', (tester) async {
    await _pump(tester, source);
    await tester.tap(find.text(S.current.Dss_Mute_Duration));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.current.Dss_One_Hour).last);
    await tester.pumpAndSettle();
    expect(source.muteDuration, JikanMuteDuration.oneHour);
    expect(find.text(S.current.Dss_One_Hour), findsOneWidget);
    expect(find.text(jikanMutedText(source)!), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(JikanSource.muteDurationKey), 'oneHour');
  });

  testWidgets('Test again: Tenrai answers -> Tenrai, no date, a message', (tester) async {
    await _pump(tester, source);
    tenraiAnswers = true;
    await tester.tap(find.text(S.current.Dss_Test_Again));
    await tester.pumpAndSettle();
    expect(find.text('Tenrai'), findsOneWidget);
    expect(find.text(S.current.Dss_Muted_Next_Open), findsNothing);
    expect(find.text(S.current.Dss_Jikan_Up), findsOneWidget);
  });

  testWidgets('French: every text of the page is translated', (tester) async {
    await _pump(tester, source, locale: const Locale('fr', 'FR'));
    expect(find.text('Sources de données'), findsWidgets);
    expect(find.text('Mettre Tenrai en pause pendant'), findsOneWidget);
    expect(find.text('Tester Tenrai à nouveau'), findsOneWidget);
    expect(find.text(S.current.Dss_Muted_Next_Open), findsOneWidget);
    expect(find.text(S.current.Dss_Next_App_Open), findsOneWidget);
    await S.load(const Locale('en'));
  });

  test('the hub entry opens this page and shows the live status', () async {
    await S.load(const Locale('en'));
    expect(AppRoutes.settingsPageFor(SettingsSection.dataSources), isA<DataSourceSettingsPage>());
    expect(SettingsSection.dataSources.title, S.current.Dss_Title);
    expect(dataSourceStatus(source), 'Jikan · ${S.current.Dss_Muted_Next_Open}');
  });
}
