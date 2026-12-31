import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/background_bootstrap.dart';
import 'package:mywatchlist/data/services/user/accounts/active_tracker_session.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'home_widget_active': true,
    });
  });

  group('Phase 5 BackgroundBootstrap & ActiveTrackerSession', () {
    test('BackgroundContainer.open hydrates storage, preferences, and binds active tracker',
        () async {
      final session = ActiveTrackerSession();
      addTearDown(session.dispose);

      final container = await BackgroundContainer.open(
        activeTracker: session,
        applyLanguage: false,
      );

      expect(container.storage.getBool('home_widget_active'), isTrue);
      expect(container.preferencesStore.read(), isNotNull);

      container.bindActiveTracker(AccountType.anilist);
      expect(session.active, AccountType.anilist);

      await container.dispose();
    });

    test('ActiveTrackerSession notifies listeners on change and clears only matching tracker', () {
      final session = ActiveTrackerSession();
      addTearDown(session.dispose);

      var notifications = 0;
      session.addListener(() => notifications++);

      session.setActive(AccountType.myanimelist);
      session.setActive(AccountType.myanimelist); // idempotent
      expect(session.active, AccountType.myanimelist);
      expect(notifications, 1);

      session.clearIf(AccountType.anilist); // non-matching -> ignored
      expect(session.active, AccountType.myanimelist);
      expect(notifications, 1);

      session.clearIf(AccountType.myanimelist);
      expect(session.active, AccountType.none);
      expect(notifications, 2);
    });

    test('legacy AccountManager and AccountManagerSingleton files are retired', () {
      expect(
        File('lib/data/services/user/accounts/account_manager.dart').existsSync(),
        isFalse,
      );
      expect(
        File('lib/data/services/user/accounts/provider/account_manager_singleton.dart')
            .existsSync(),
        isFalse,
      );
    });
  });
}
