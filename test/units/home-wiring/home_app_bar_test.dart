import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/auth/mal_web_session.dart';
import 'package:mywatchlist/data/services/user/accounts/account_bloc.dart';
import 'package:mywatchlist/data/services/user/language/language_bloc.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/homeappbar.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCookies implements WebViewCookies {
  String? jar;

  @override
  Future<String?> read(String url) async => jar;

  @override
  Future<void> clear(String url) async => jar = null;
}

class _FixedAccountBloc extends AccountBloc {
  _FixedAccountBloc(AccountType tracker) {
    emit(AccountLoaded(
      selectedAccountType: tracker,
      profileImageUrl: null,
      availableAccounts: const [],
    ));
  }
}

Future<void> _pump(
  WidgetTester tester, {
  Locale? locale,
  bool showSearch = false,
  bool showMessages = false,
  MalWebSession? malSession,
  AccountBloc? accountBloc,
}) {
  return tester.pumpWidget(BlocProvider(
    create: (_) => accountBloc ?? AccountBloc(),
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
        body: AppBarHome(
          showSettings: true,
          showSearch: showSearch,
          showMessages: showMessages,
          malSession: malSession,
        ),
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

  testWidgets('topbar action icons use optically balanced sizes and show Messages only when MAL session is connected',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await LanguageBloc.apply('en');
    final bloc = _FixedAccountBloc(AccountType.myanimelist);
    final cookies = _FakeCookies();
    final session = MalWebSession(cookies: cookies, platformSupported: true);
    await session.ensureLoaded();

    await _pump(tester, showMessages: true, malSession: session, accountBloc: bloc);
    await tester.pumpAndSettle();

    // Topbar icons use optically balanced sizing so square/gear/ribbon glyphs look equal.
    final settingsIcon = tester.widget<Icon>(find.byIcon(Icons.settings_outlined));
    final bookmarkIcon = tester.widget<Icon>(find.byIcon(Icons.bookmark_outline_rounded));
    final calendarIcon = tester.widget<Icon>(find.byIcon(Icons.calendar_today_rounded));
    expect(settingsIcon.size, 22.0);
    expect(bookmarkIcon.size, 23.5);
    expect(calendarIcon.size, 20.0);

    // Disconnected session hides Messages button.
    expect(find.byIcon(Icons.mail_outline_rounded), findsNothing);

    // Connected MAL web session reveals Messages button with optically balanced icon.
    cookies.jar = 'MALSESSIONID=abc; is_logged_in=1';
    expect(await session.captureFromWebView(username: 'test'), isTrue);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.mail_outline_rounded), findsOneWidget);
    expect(tester.widget<Icon>(find.byIcon(Icons.mail_outline_rounded)).size, 22.0);
  });
}
