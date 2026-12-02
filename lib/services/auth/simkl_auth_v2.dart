import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_custom_tabs/flutter_custom_tabs.dart' as custom_tabs;
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_api.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_user.dart';
import 'package:mywatchlist/services/auth/simkl_auth.dart';
import 'package:mywatchlist/services/auth/simkl_authresp.dart';
import 'package:mywatchlist/user/base_user.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Simkl sign in: Custom Tabs on Android (Simkl asks for the platform's secure browser, never an
/// embedded WebView), flutter_web_auth_2 elsewhere; the redirect comes back through app_links
/// (`main.dart` calls [checkIfSignIn]).
///
/// With a V2 client id (`SIMKL_V2_CLIENT_ID`) every new sign in, and every "sign in again" of a
/// V1 session, goes through AUTH V2: `/oauth2/authorize` with PKCE S256 and the
/// `media:read media:write` scopes, then `/oauth2/token`. Without one it stays on AUTH V1.
class SimklAuthV2 {
  SimklAuthV2({
    http.Client Function()? httpClient,
    Future<({String name, String avatar})?> Function()? fetchProfile,
    DateTime Function()? now,
  })  : _httpClient = httpClient ?? http.Client.new,
        _fetchProfile = fetchProfile ?? _defaultProfile,
        _now = now ?? DateTime.now;

  final http.Client Function() _httpClient;
  final Future<({String name, String avatar})?> Function() _fetchProfile;
  final DateTime Function() _now;

  // Pending flow (SharedPreferences): survives the app being killed while the browser is open.
  static const String _stateKey = 'simkl_oauth_state';
  static const String _verifierKey = 'simkl_oauth_verifier';
  static const String _versionKey = 'simkl_oauth_version';
  static const String _createdAtKey = 'simkl_oauth_created_at';
  static const Duration stateTtl = Duration(minutes: 10);
  static const Duration _tokenTimeout = Duration(seconds: 20);

  static bool _exchangeInFlight = false;
  static AppLifecycleListener? _resumeResetListener;
  static Timer? _resumeResetTimer;

  String get _redirectUri => Constants.simklRedirectUri;

  static Future<({String name, String avatar})?> _defaultProfile() async {
    final profile = await SimklUser(client: SimklApi.sessionClient).getUserInfo();
    return (name: profile.name, avatar: profile.avatar);
  }

  static void _cancelResumeReset() {
    _resumeResetTimer?.cancel();
    _resumeResetTimer = null;
    _resumeResetListener?.dispose();
    _resumeResetListener = null;
  }

  /// Clears any pending OAuth flow and cancels any armed resume reset timer.
  static Future<void> clearPendingFlow() async {
    _cancelResumeReset();
    final prefs = await SharedPreferences.getInstance();
    await _clearFlow(prefs);
  }

  void _armResumeReset() {
    _cancelResumeReset();
    _resumeResetListener = AppLifecycleListener(
      onResume: () {
        _resumeResetTimer?.cancel();
        _resumeResetTimer = Timer(const Duration(milliseconds: 1500), () {
          if (UserSimklV2.instance.getStatus() == AuthStatus.INPROGRESS) {
            unawaited(clearPendingFlow());
            _endWithoutSignIn();
          }
          _cancelResumeReset();
        });
      },
    );
  }

  /// A sign in that did not finish leaves a still-working session signed in. The redirect may
  /// reach another instance than the one that opened the browser (Android: `main.dart`), so this
  /// looks at the stored session, not at what this instance saw.
  void _endWithoutSignIn() {
    final user = UserSimklV2.instance;
    user.setStatus(user.accessToken != null ? AuthStatus.AUTHENTICATED : AuthStatus.UNAUTHENTICATED);
    user.notifyAccountChange();
  }

  /// Starts the sign in. Returns false when it could not start or failed at once; on Android it
  /// returns true once the browser is open and the redirect finishes the job.
  Future<bool> handleSignIn({BuildContext? context}) async {
    final user = UserSimklV2.instance;
    if (user.getStatus() == AuthStatus.INPROGRESS) return false; // double tap

    user.setStatus(AuthStatus.INPROGRESS);
    user.notifyAccountChange();

    try {
      return await _oAuthSignIn(context: context);
    } catch (e) {
      if (kDebugMode) debugPrint('Simkl sign in failed (${e.runtimeType})');
      await clearPendingFlow();
      _endWithoutSignIn();
      return false;
    }
  }

  /// The consent URL of a new flow, its state and verifier saved for the redirect.
  @visibleForTesting
  Future<Uri> startFlow() async {
    final state = SimklOAuth2.randomToken(48);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_stateKey, state);
    await prefs.setInt(_createdAtKey, _now().millisecondsSinceEpoch);
    if (SimklOAuth2.isConfigured) {
      final verifier = SimklOAuth2.randomToken(64);
      await prefs.setString(_verifierKey, verifier);
      await prefs.setString(_versionKey, 'v2');
      return SimklOAuth2.authorizeUri(
        clientId: SimklOAuth2.clientId,
        redirectUri: _redirectUri,
        state: state,
        codeChallenge: SimklOAuth2.challengeOf(verifier),
      );
    }
    await prefs.remove(_verifierKey);
    await prefs.setString(_versionKey, 'v1');
    return Uri.parse(Constants.simklOAuthEndPoint).replace(queryParameters: {
      'response_type': 'code',
      'client_id': Constants.simklClientId,
      'redirect_uri': _redirectUri,
      'state': state,
    });
  }

  Future<bool> _oAuthSignIn({BuildContext? context}) async {
    final url = await startFlow();
    if (!kIsWeb && Platform.isAndroid) {
      if (context != null && context.mounted) {
        return _androidAuth(url, context);
      }
      return _androidAuth(url, null);
    }
    // Desktop: system browser; iOS and the rest: the platform's web auth session.
    final result = await FlutterWebAuth2.authenticate(
      url: url.toString(),
      callbackUrlScheme: Constants.simklCallbackScheme,
      options: FlutterWebAuth2Options(
        useWebview: !(!kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS)),
      ),
    );
    return checkIfSignIn(Uri.parse(result));
  }

  Future<bool> _androidAuth(Uri url, BuildContext? context) async {
    _armResumeReset();
    try {
      final colors = context != null && context.mounted ? Theme.of(context).colorScheme : null;
      await custom_tabs.launchUrl(
        url,
        customTabsOptions: custom_tabs.CustomTabsOptions(
          colorSchemes: colors != null
              ? custom_tabs.CustomTabsColorSchemes.defaults(toolbarColor: colors.surface)
              : null,
          shareState: custom_tabs.CustomTabsShareState.off,
          urlBarHidingEnabled: true,
          showTitle: true,
        ),
        safariVCOptions: custom_tabs.SafariViewControllerOptions(
          preferredBarTintColor: colors?.surface,
          preferredControlTintColor: colors?.primary,
          barCollapsingEnabled: true,
        ),
      );
      return true; // the redirect is handled by app_links
    } catch (_) {
      _cancelResumeReset();
      rethrow;
    }
  }

  /// Handles the redirect `com.teen.mywatchlist://simkl-callback?code=…&state=…`.
  ///
  /// The state must match the saved one (CSRF), a V2 redirect must come from Simkl's issuer when
  /// it names one, and an `error` (refusal) ends the flow. The code is exchanged once: Simkl
  /// consumes it even when the exchange fails. Duplicate/missing-state callbacks return `false`
  /// without touching [UserSimklV2.status].
  Future<bool> checkIfSignIn(Uri? uri) async {
    if (uri == null) return false;
    if (_exchangeInFlight) return false;
    _exchangeInFlight = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final expected = prefs.getString(_stateKey);
      final verifier = prefs.getString(_verifierKey);
      final version = prefs.getString(_versionKey);
      final createdAtMs = prefs.getInt(_createdAtKey);

      // Missing saved flow: duplicate or stray callback. Never mutate AuthStatus.
      if (expected == null || expected.isEmpty) {
        return false;
      }

      // Immediately clear saved flow (no await between getString and remove) before token POST.
      final clearing = _clearFlow(prefs);
      await clearing;

      _cancelResumeReset();
      if (!kIsWeb && Platform.isAndroid) {
        unawaited(custom_tabs.closeCustomTabs().catchError((_) {}));
      }

      final params = uri.queryParameters;
      final code = params['code'];
      final state = params['state'];
      final iss = params['iss'];
      final expired = createdAtMs == null ||
          _now().millisecondsSinceEpoch - createdAtMs > stateTtl.inMilliseconds;

      final valid = !expired &&
          state == expected &&
          params['error'] == null &&
          code != null &&
          code.isNotEmpty &&
          (version != 'v2' || ((iss == null || iss == SimklOAuth2.issuer) && verifier != null));
      if (!valid) {
        _endWithoutSignIn();
        return false;
      }

      final auth = version == 'v2'
          ? await _exchangeV2(code, verifier!)
          : await _exchangeV1(code);
      if (auth == null) {
        _endWithoutSignIn();
        return false;
      }
      await _finishSignIn(auth);
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('Simkl token exchange failed (${e.runtimeType})');
      _endWithoutSignIn();
      return false;
    } finally {
      _exchangeInFlight = false;
    }
  }

  Future<SimklAuthResponse?> _exchangeV2(String code, String verifier) async {
    final client = _httpClient();
    try {
      final response = await SimklOAuth2.postForm(
        client,
        SimklOAuth2.tokenUri,
        SimklOAuth2.codeGrant(
          code: code,
          codeVerifier: verifier,
          clientId: SimklOAuth2.clientId,
          redirectUri: _redirectUri,
        ),
      ).timeout(_tokenTimeout);
      final auth = SimklOAuth2.parseToken(response);
      if (auth == null) {
        if (kDebugMode) {
          debugPrint('Simkl V2 token exchange refused: ${response.statusCode} '
              '${SimklOAuth2.errorOf(response) ?? ''}');
        }
      } else if (!auth.canWrite) {
        if (kDebugMode) {
          debugPrint('Simkl granted read-only access (${auth.scope})');
        }
      }
      return auth;
    } finally {
      client.close();
    }
  }

  Future<SimklAuthResponse?> _exchangeV1(String code) async {
    final client = _httpClient();
    try {
      final response = await client
          .post(
            Uri.parse(Constants.simklTokenEndPoint),
            headers: const {'Content-Type': 'application/json'},
            body: json.encode({
              'code': code,
              'client_id': Constants.simklClientId.trim(),
              'client_secret': Constants.simklClientSecret.trim(),
              'redirect_uri': _redirectUri,
              'grant_type': 'authorization_code',
            }),
          )
          .timeout(_tokenTimeout);
      if (response.statusCode != 200) {
        if (kDebugMode) {
          debugPrint('Simkl V1 token exchange refused: ${response.statusCode}');
        }
        return null;
      }
      final data = json.decode(response.body);
      if (data is! Map<String, dynamic> || data['access_token'] is! String) return null;
      return SimklAuthResponse.fromJson(data);
    } finally {
      client.close();
    }
  }

  Future<void> _finishSignIn(SimklAuthResponse auth) async {
    final user = UserSimklV2.instance;
    user.setAuthResponse(auth);
    user.setStatus(AuthStatus.AUTHENTICATED);
    user.notifyAccountChange();
    try {
      final profile = await _fetchProfile();
      if (profile != null) user.setUserInfo(profile.name, profile.avatar);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Simkl profile fetch failed (${e.runtimeType})');
      }
    }
  }

  static Future<void> _clearFlow(SharedPreferences prefs) {
    final r1 = prefs.remove(_stateKey);
    final r2 = prefs.remove(_verifierKey);
    final r3 = prefs.remove(_versionKey);
    final r4 = prefs.remove(_createdAtKey);
    return Future.wait([r1, r2, r3, r4]);
  }

  /// Ends the V2 grant on Simkl (`/oauth2/revoke`, best effort: always 200, never blocks the
  /// sign out), then clears the local session. V1 has no revocation endpoint.
  Future<void> signOut() async {
    final user = UserSimklV2.instance;
    final auth = user.authResponse;
    final token = auth?.refreshToken ?? auth?.accessToken;
    if (auth != null && auth.isV2 && token != null && SimklOAuth2.isConfigured) {
      final client = _httpClient();
      try {
        await SimklOAuth2.postForm(client, SimklOAuth2.revokeUri, {
          'token': token,
          'client_id': SimklOAuth2.clientId,
        }).timeout(const Duration(seconds: 10));
      } catch (e) {
        if (kDebugMode) debugPrint('Simkl revoke failed (${e.runtimeType})');
      } finally {
        client.close();
      }
    }
    user.clear();
    await clearPendingFlow();
  }
}
