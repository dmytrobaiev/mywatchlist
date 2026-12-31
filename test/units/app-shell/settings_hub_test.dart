import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/shell/open_screen.dart';
import 'package:mywatchlist/ui/features/settings/views/about_settings.dart';
import 'package:mywatchlist/ui/features/settings/views/settings_page.dart';
import 'package:mywatchlist/data/services/user/language/language_bloc.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester tester, Widget home, {Locale? locale}) {
  return tester.pumpWidget(MaterialApp(
    locale: locale,
    supportedLocales: S.delegate.supportedLocales,
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: home,
  ));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    return LanguageBloc.apply('en');
  });

  testWidgets('the hub lists every settings page',
      (tester) async {
    await _pump(tester, const SettingsPage());
    await tester.pumpAndSettle();
    for (final section in SettingsSection.values) {
      await tester.scrollUntilVisible(find.text(section.title), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text(section.title), findsOneWidget, reason: section.name);
    }
  });

  testWidgets('a settings tile opens a real page, not a stub', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'MyWatchList',
      packageName: 'app.mywatchlist',
      version: '2026.10.1',
      buildNumber: '1',
      buildSignature: '',
    );
    await _pump(tester, const SettingsPage());
    await tester.pumpAndSettle();
    final about = find.text(SettingsSection.about.title);
    await tester.scrollUntilVisible(about, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(about);
    await tester.pumpAndSettle();
    await tester.tap(about);
    await tester.pumpAndSettle();
    expect(find.byType(AboutSettingsPage), findsOneWidget);
  });

  testWidgets('the Info group offers the frame store before About', (tester) async {
    await _pump(tester, const SettingsPage());
    await tester.pumpAndSettle();
    final store = find.text(S.current.Afr_Get_Frame);
    await tester.scrollUntilVisible(store, 200, scrollable: find.byType(Scrollable).first);
    expect(store, findsOneWidget);
    expect(tester.getTopLeft(store).dy, lessThan(tester.getTopLeft(find.text(SettingsSection.about.title)).dy));
  });

  testWidgets('the hub is translated', (tester) async {
    await _pump(tester, const SettingsPage(), locale: const Locale('fr', 'FR'));
    await tester.pumpAndSettle();
    expect(find.text('Apparence'), findsOneWidget);
    expect(find.text('Appearance'), findsNothing);
    addTearDown(() => LanguageBloc.apply('en'));
  });

  testWidgets('the startup loader shows a progress bar', (tester) async {
    await _pump(tester, const AppStartupLoader());
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });
}
