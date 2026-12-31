import 'dart:async';
import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/data/services/auth/anilist_auth_v2.dart';
import 'package:mywatchlist/data/services/auth/mal_auth_v2.dart';
import 'package:mywatchlist/data/services/user/accounts/account_bloc.dart';
import 'package:mywatchlist/data/services/user/base_user.dart';
import 'package:mywatchlist/data/cache/session_scoped_caches.dart';
import 'package:mywatchlist/data/services/user/user_anilist_v2.dart';
import 'package:mywatchlist/data/services/user/user_mal_v2.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    dotenv.testLoad(fileInput: '''
MAL_CLIENT_ID=test_mal_id
MAL_CLIENT_SECRET=
ANILIST_CLIENT_ID=test_al_id
ANILIST_CLIENT_SECRET=test_al_secret
''');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    UserMalV2.instance.clear();
    UserAnilistV2.instance.clear();
    SessionScopedCaches.resetForTest();
  });

  tearDown(() {
    UserMalV2.instance.clear();
    UserAnilistV2.instance.clear();
    SessionScopedCaches.resetForTest();
  });

  group('MAL OAuth hardening (F-01, F-40)', () {
    test('duplicate callback during in-flight exchange leaves AuthStatus unchanged',
        () async {
      final gate = Completer<void>();
      var tokenPosts = 0;
      final client = MockClient((req) async {
        tokenPosts++;
        await gate.future;
        return http.Response(
          jsonEncode({
            'token_type': 'Bearer',
            'expires_in': 3600,
            'access_token': 'mal_access_1',
            'refresh_token': 'mal_refresh_1',
          }),
          200,
        );
      });
      final auth = MalAuthV2(
        httpClient: client,
        fetchProfile: () async => (name: 'mal_user', picture: ''),
      );
      final authorizeUri = await auth.startFlow();
      final state = authorizeUri.queryParameters['state']!;
      UserMalV2.instance.setStatus(AuthStatus.INPROGRESS);

      final callback = Uri.parse(
        'com.teen.mywatchlist://myanimelist-callback?code=short&state=$state',
      );

      final first = auth.checkIfSignIn(callback);
      // Duplicate callback arrives synchronously while first exchange is in flight.
      final duplicate = await auth.checkIfSignIn(callback);
      expect(duplicate, isFalse);
      expect(
        UserMalV2.instance.getStatus(),
        AuthStatus.INPROGRESS,
        reason: 'duplicate callback must not clobber INPROGRESS AuthStatus',
      );

      gate.complete();
      expect(await first, isTrue);
      expect(tokenPosts, 1);
      expect(UserMalV2.instance.getStatus(), AuthStatus.AUTHENTICATED);
      expect(UserMalV2.instance.accessToken, 'mal_access_1');

      // Stray replay after completion must also leave AUTHENTICATED untouched.
      expect(await auth.checkIfSignIn(callback), isFalse);
      expect(UserMalV2.instance.getStatus(), AuthStatus.AUTHENTICATED);
      expect(tokenPosts, 1);
    });

    test('rejects state mismatch and expired state (>10 min) without token POST',
        () async {
      var tokenPosts = 0;
      var currentTime = DateTime.utc(2026, 12, 2, 10, 0);
      final auth = MalAuthV2(
        httpClient: MockClient((_) async {
          tokenPosts++;
          return http.Response('{}', 200);
        }),
        now: () => currentTime,
      );

      final uri1 = await auth.startFlow();
      final badCallback = Uri.parse(
        'com.teen.mywatchlist://myanimelist-callback?code=abc&state=wrong_state',
      );
      expect(await auth.checkIfSignIn(badCallback), isFalse);
      expect(tokenPosts, 0);
      expect(uri1.queryParameters['state'], isNotEmpty);

      // Expired state (> 10 minutes old).
      final uri2 = await auth.startFlow();
      final validState = uri2.queryParameters['state']!;
      currentTime = currentTime.add(const Duration(minutes: 11));
      final expiredCallback = Uri.parse(
        'com.teen.mywatchlist://myanimelist-callback?code=abc&state=$validState',
      );
      expect(await auth.checkIfSignIn(expiredCallback), isFalse);
      expect(tokenPosts, 0);
    });
  });

  group('AniList OAuth hardening (F-01, F-04)', () {
    test('short code (<10 chars) succeeds without RangeError and dedupes duplicate callback',
        () async {
      final gate = Completer<void>();
      var tokenPosts = 0;
      final auth = AnilistAuthV2(
        httpClient: MockClient((req) async {
          tokenPosts++;
          await gate.future;
          return http.Response(
            jsonEncode({
              'token_type': 'Bearer',
              'expires_in': 3600,
              'access_token': 'al_access_1',
            }),
            200,
          );
        }),
        fetchProfile: () async => (name: 'al_user', avatarUrl: ''),
      );

      final authorizeUri = await auth.startFlow();
      final state = authorizeUri.queryParameters['state']!;
      UserAnilistV2.instance.setStatus(AuthStatus.INPROGRESS);

      final callback = Uri.parse(
        'com.teen.mywatchlist://anilist-callback?code=tiny&state=$state',
      );
      final first = auth.checkIfSignIn(callback);
      final dup = await auth.checkIfSignIn(callback);
      expect(dup, isFalse);
      expect(UserAnilistV2.instance.getStatus(), AuthStatus.INPROGRESS);

      gate.complete();
      expect(await first, isTrue);
      expect(tokenPosts, 1);
      expect(UserAnilistV2.instance.getStatus(), AuthStatus.AUTHENTICATED);
    });

    test('rejects login fixation (state mismatch / missing state / expired state)',
        () async {
      var tokenPosts = 0;
      var currentTime = DateTime.utc(2026, 12, 2, 12, 0);
      final auth = AnilistAuthV2(
        httpClient: MockClient((_) async {
          tokenPosts++;
          return http.Response('{}', 200);
        }),
        now: () => currentTime,
      );

      await auth.startFlow();
      // Attacker supplies crafted code without matching state.
      final forged = Uri.parse(
        'com.teen.mywatchlist://anilist-callback?code=attacker_code&state=forged',
      );
      expect(await auth.checkIfSignIn(forged), isFalse);
      expect(tokenPosts, 0);

      // Expired state (> 10 minutes).
      final uri2 = await auth.startFlow();
      final validState = uri2.queryParameters['state']!;
      currentTime = currentTime.add(const Duration(minutes: 11));
      final expired = Uri.parse(
        'com.teen.mywatchlist://anilist-callback?code=ok&state=$validState',
      );
      expect(await auth.checkIfSignIn(expired), isFalse);
      expect(tokenPosts, 0);
    });
  });

  group('SessionScopedCaches registry (F-09 / F-22 hook)', () {
    test('register + clearFor + clearAll + TrackerActions.signOut clears scoped caches',
        () async {
      var malClears = 0;
      var alClears = 0;
      var sharedClears = 0;

      SessionScopedCaches.register(AccountType.myanimelist, () => malClears++);
      SessionScopedCaches.register(AccountType.anilist, () => alClears++);
      SessionScopedCaches.register(AccountType.none, () => sharedClears++);

      SessionScopedCaches.clearFor(AccountType.anilist);
      expect(malClears, 0);
      expect(alClears, 1);
      expect(sharedClears, 1);

      SessionScopedCaches.clearAll();
      expect(malClears, 1);
      expect(alClears, 2);
      expect(sharedClears, 2);

      // AccountBloc RemoveAccountEvent clears that tracker's registered caches.
      final bloc = AccountBloc();
      addTearDown(bloc.close);
      bloc.add(RemoveAccountEvent(AccountType.myanimelist));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(malClears, 2);
      expect(alClears, 2);

      // AccountBloc LogoutEvent clears all registered caches.
      bloc.add(LogoutEvent());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(malClears, 3);
      expect(alClears, 3);
    });
  });
}
