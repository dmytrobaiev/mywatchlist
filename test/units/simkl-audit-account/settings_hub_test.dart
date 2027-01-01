import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/apps/simkl/simkl_settings_page.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/theme/theme_bloc.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_start_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  testWidgets('the account tile follows a new sign-in (L4)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    SimklStartTab.instance.reset();
    final user = UserSimklV2.instance;
    final before = user.username;
    addTearDown(() => user.username = before);
    user.username = 'old_name';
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
      child: MaterialApp(localizationsDelegates: const [S.delegate], home: const SimklSettingsPage()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('old_name'), findsOneWidget);

    user.setUserInfo('new_name', '');
    await tester.pumpAndSettle();
    expect(find.text('new_name'), findsOneWidget);
    expect(find.text('old_name'), findsNothing);
  });
}
