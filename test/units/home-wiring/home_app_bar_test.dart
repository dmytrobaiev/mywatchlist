import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/widgets/MAL/home/homeappbar.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester, {
  Locale? locale,
  bool showSearch = false,
}) {
  return tester.pumpWidget(BlocProvider(
    create: (_) => AccountBloc(),
    child: MaterialApp(
      locale: locale ?? const Locale('en'),
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: AppBarHome(showSettings: true, showSearch: showSearch),
      ),
    ),
  ));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the sidebar avatar is no longer shown in AppBarHome', (tester) async {
    await LanguageBloc.apply('en');
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(find.byTooltip('Menu. Long press to switch account'), findsNothing);
    expect(find.byTooltip('Search'), findsNothing);
  });

  testWidgets('the shortcut buttons have translated tooltips when enabled', (tester) async {
    await LanguageBloc.apply('fr_FR');
    await _pump(tester, locale: const Locale('fr', 'FR'), showSearch: true);
    await tester.pumpAndSettle();
    for (final tooltip in ['Recherche', 'Signets', 'Calendrier', 'Paramètres']) {
      expect(find.byTooltip(tooltip), findsOneWidget, reason: tooltip);
    }
    await LanguageBloc.apply('en');
  });
}
