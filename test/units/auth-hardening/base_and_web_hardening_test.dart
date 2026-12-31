import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_client.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_store.dart';
import 'package:mywatchlist/data/services/auth/mal_authresp.dart';
import 'package:mywatchlist/data/services/auth/mal_web_session.dart';
import 'package:mywatchlist/data/services/auth/retry_policy.dart';
import 'package:mywatchlist/data/services/user/base_user.dart';

class _TestUser extends BaseUser<AuthResponse> {
  _TestUser({
    this.refreshable = true,
    this.testClientId = '  cid  ',
    this.testClientSecret = '   ',
  });

  final bool refreshable;
  final String testClientId;
  final String testClientSecret;

  @override
  bool get supportsRefresh =>
      refreshable && (refreshToken?.isNotEmpty ?? false);

  @override
  String get authResponseKey => 'test_hardening_auth';

  @override
  String get usernameKey => 'test_hardening_user';

  @override
  String get profileImageKey => 'test_hardening_img';

  @override
  String get clientId => testClientId;

  @override
  String get clientSecret => testClientSecret;

  @override
  String get redirectUri => 'com.teen.mywatchlist://test-callback';

  @override
  String get tokenEndPoint => 'https://auth.test/token';

  @override
  AuthResponse? authResponseFromJson(Map<String, dynamic> json) =>
      AuthResponse.fromJson(json);

  @override
  Map<String, dynamic>? authResponseToJson(AuthResponse? r) => r?.toJson();

  @override
  String? get accessToken => authResponse?.accessToken;

  @override
  String? get refreshToken => authResponse?.refreshToken;

  @override
  DateTime? get tokenExpiryTime {
    final a = authResponse;
    if (a?.createdTime == null || a?.expiresIn == null) return null;
    return a!.createdTime!.add(Duration(seconds: a.expiresIn!));
  }
}

class _FakeCookies implements WebViewCookies {
  String? jar;
  int clears = 0;
  _FakeCookies([this.jar]);

  @override
  Future<String?> read(String url) async => jar;

  @override
  Future<void> clear(String url) async {
    clears++;
    jar = null;
  }
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('BaseUser hardening (F-02, F-05, F-06)', () {
    test('F-05: empty/whitespace client_secret is omitted and client_id trimmed',
        () async {
      late http.Request seen;
      final user = _TestUser(testClientId: '  my_cid  ', testClientSecret: '  ')
        ..clientFactory = (() => MockClient((req) async {
              seen = req;
              return http.Response(
                jsonEncode({
                  'access_token': 'A2',
                  'refresh_token': 'R2',
                  'expires_in': 3600,
                }),
                200,
              );
            }))
        ..retryPolicy = RetryPolicy(sleep: (_) async {});
      user.setAuthResponse(AuthResponse(
        accessToken: 'A1',
        refreshToken: 'R1',
        expiresIn: 3600,
        createdTime: DateTime.now(),
      ));

      expect(await user.refreshAccessToken(), isTrue);
      expect(seen.bodyFields['client_id'], 'my_cid');
      expect(seen.bodyFields.containsKey('client_secret'), isFalse);
    });

    test('F-06: clear() during in-flight refresh does not resurrect session',
        () async {
      final gate = Completer<void>();
      final user = _TestUser()
        ..clientFactory = (() => MockClient((req) async {
              await gate.future;
              return http.Response(
                jsonEncode({
                  'access_token': 'RESURRECTED',
                  'refresh_token': 'R2',
                  'expires_in': 3600,
                }),
                200,
              );
            }))
        ..retryPolicy = RetryPolicy(sleep: (_) async {});
      user.setAuthResponse(AuthResponse(
        accessToken: 'A1',
        refreshToken: 'R1',
        expiresIn: 3600,
        createdTime: DateTime.now(),
      ));

      final refreshFuture = user.refreshAccessToken();
      await Future<void>.delayed(Duration.zero);
      user.clear();
      gate.complete();

      expect(await refreshFuture, isFalse);
      expect(user.status, AuthStatus.UNAUTHENTICATED);
      expect(user.authResponse, isNull);
      expect(user.accessToken, isNull);
    });

    test('F-06: stale 401 after clear + re-login does not wipe new session',
        () async {
      final apiGate = Completer<void>();
      final user = _TestUser(refreshable: false)
        ..clientFactory = (() => MockClient((req) async {
              await apiGate.future;
              return http.Response('{"error":"invalid_token"}', 401);
            }))
        ..retryPolicy = RetryPolicy(sleep: (_) async {});
      user.setAuthResponse(AuthResponse(accessToken: 'OLD'));

      final reqFuture = user.sendAuthenticated(
        (c, t) => c.get(Uri.parse('https://api.test/me'),
            headers: {'Authorization': 'Bearer $t'}),
      );
      await Future<void>.delayed(Duration.zero);

      user.clear();
      user.setAuthResponse(AuthResponse(accessToken: 'NEW'));
      apiGate.complete();

      await reqFuture;
      expect(user.status, AuthStatus.AUTHENTICATED);
      expect(user.needsReLogin, isFalse);
      expect(user.accessToken, 'NEW');
    });

    test('F-02: corrupted JSON in secure storage recovers cleanly', () async {
      FlutterSecureStorage.setMockInitialValues({
        'test_hardening_auth': '{not valid json',
        'test_hardening_user': 'alice',
      });
      final user = _TestUser();

      await user.loadFromPreferences();

      expect(user.status, AuthStatus.UNAUTHENTICATED);
      expect(user.authResponse, isNull);
      expect(user.username, isNull);
      expect(
        await const FlutterSecureStorage().read(key: 'test_hardening_auth'),
        isNull,
      );
    });
  });

  group('MalWebClient hop-0 host & scheme guard (F-42)', () {
    test('refuses foreign host and plaintext HTTP at hop 0 without sending',
        () async {
      var calls = 0;
      final session = MalWebSession(
        cookies: _FakeCookies('MALSESSIONID=secret; is_logged_in=1'),
        platformSupported: true,
      );
      await session.captureFromWebView(username: 'tester');
      final client = MalWebClient(
        session: session,
        minGap: Duration.zero,
        clientFactory: () => MockClient((req) async {
          calls++;
          return http.Response('ok', 200);
        }),
      );

      await expectLater(
        () => client.get('https://evil.example/steal'),
        throwsArgumentError,
      );
      await expectLater(
        () => client.get('http://myanimelist.net/profile/tester'),
        throwsArgumentError,
      );
      await expectLater(
        () => client.get('//evil.example/steal'),
        throwsArgumentError,
      );
      await expectLater(
        () => client.postForm('https://evil.example/steal', {'a': '1'}),
        throwsArgumentError,
      );
      await expectLater(
        () => client.postJson('https://evil.example/steal', {'a': 1}),
        throwsArgumentError,
      );
      expect(calls, 0);
    });
  });

  group('MalWebStore & AuthResponse null safety (F-09, F-45)', () {
    test('MalWebStore.load(null) clears sections and user', () async {
      final store = MalWebStore(saveDelay: const Duration(seconds: 10));
      await store.load('alice');
      store.write('inbox', [1, 2, 3]);
      expect(store.read('inbox'), [1, 2, 3]);

      await store.load(null);
      expect(store.user, isNull);
      expect(store.read('inbox'), isNull);
    });

    test('AuthResponse.toJson keeps null createdTime as null', () {
      final json = AuthResponse(accessToken: 'tok').toJson();
      expect(json['created_time'], isNull);
    });
  });
}
