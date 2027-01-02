import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/startup/mal_account_sync_listener.dart';

class _Signal extends ChangeNotifier {
  void fire() => notifyListeners();
}

void main() {
  group('MalAccountSyncListener', () {
    test('ignores unrelated notifications when MAL auth and username are unchanged', () {
      var malAuth = true;
      String? malUser = 'alice';
      final loadedUsers = <String?>[];
      var syncCalls = 0;

      final signal = _Signal();
      final listener = MalAccountSyncListener(
        readMalAuthenticated: () => malAuth,
        readMalUsername: () => malUser,
        loadWebStore: (u) async => loadedUsers.add(u),
        syncListStatus: () async => syncCalls++,
      )..attach(signal);

      signal.fire();
      malUser = '  alice  ';
      signal.fire();

      expect(loadedUsers, isEmpty);
      expect(syncCalls, 0);

      listener.detach();
    });

    test('triggers web store load and list sync on MAL sign-in, switch, and sign-out', () {
      var malAuth = false;
      String? malUser;
      final loadedUsers = <String?>[];
      var syncCalls = 0;

      final signal = _Signal();
      final listener = MalAccountSyncListener(
        readMalAuthenticated: () => malAuth,
        readMalUsername: () => malUser,
        loadWebStore: (u) async => loadedUsers.add(u),
        syncListStatus: () async => syncCalls++,
      )..attach(signal);

      // Sign in as alice
      malAuth = true;
      malUser = 'alice';
      signal.fire();
      expect(loadedUsers, ['alice']);
      expect(syncCalls, 1);

      // Unrelated update (e.g. token refresh or AniList login)
      signal.fire();
      expect(loadedUsers, ['alice']);
      expect(syncCalls, 1);

      // Switch to bob
      malUser = 'bob';
      signal.fire();
      expect(loadedUsers, ['alice', 'bob']);
      expect(syncCalls, 2);

      // Sign out
      malAuth = false;
      malUser = null;
      signal.fire();
      expect(loadedUsers, ['alice', 'bob', null]);
      expect(syncCalls, 3);

      // Auth flips without username change (session expired while username cached)
      malAuth = true;
      signal.fire();
      expect(loadedUsers, ['alice', 'bob', null]);
      expect(syncCalls, 4);

      listener.detach();
    });

    test('attach is idempotent and detach stops notifications', () {
      var malAuth = false;
      var syncCalls = 0;

      final signal = _Signal();
      final listener = MalAccountSyncListener(
        readMalAuthenticated: () => malAuth,
        readMalUsername: () => null,
        loadWebStore: (_) async {},
        syncListStatus: () async => syncCalls++,
      )
        ..attach(signal)
        ..attach(signal);

      malAuth = true;
      signal.fire();
      expect(syncCalls, 1);

      listener.detach();
      malAuth = false;
      signal.fire();
      expect(syncCalls, 1);
    });
  });
}
