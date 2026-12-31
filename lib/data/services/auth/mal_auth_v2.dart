import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_custom_tabs/flutter_custom_tabs.dart' as custom_tabs;
import 'package:flutter_custom_tabs/flutter_custom_tabs_lite.dart' as custom_tabs_lite;
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_client.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_store.dart';
import 'package:mywatchlist/data/services/auth/auth_webview.dart';
import 'package:mywatchlist/data/services/auth/mal_authresp.dart';
import 'package:mywatchlist/data/services/auth/mal_web_session.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_user.dart';
import 'package:mywatchlist/data/services/user/user_mal_v2.dart';
import 'package:mywatchlist/data/services/user/base_user.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// MAL sign in. On Android it opens the browser (tokens only). With `webSession` it runs in
/// the in-app [AuthWebView]: when the OAuth redirect arrives, that WebView holds MAL's website
/// cookies, which [MalWebSession] stores next to the tokens (comments and other website
/// features). Desktop uses flutter_web_auth_2.
class MalAuthV2 {
  /// [httpClient], [now], and [fetchProfile] are injectable for tests.
  MalAuthV2({
    http.Client? httpClient,
    DateTime Function()? now,
    Future<({String name, String picture})?> Function()? fetchProfile,
  })  : _http = httpClient,
        _now = now ?? DateTime.now,
        _fetchProfile = fetchProfile;

  final http.Client? _http;
  final DateTime Function() _now;
  final Future<({String name, String picture})?> Function()? _fetchProfile;

  final String clientId = Constants.malclientId.trim();
  final String clientSecret = Constants.malClientSecret.trim();
  final String redirectUri = Constants.malredirectUri;
  final String oauthEndPoint = Constants.maloauthEndPoint;
  final String tokenEndPoint = Constants.maltokenEndPoint;

  static const String _challengeKey = 'mal_code_challenge';
  static const String _stateKey = 'mal_oauth_state';
  static const String _stateCreatedAtKey = 'mal_oauth_state_created_at';
  static const Duration stateTtl = Duration(minutes: 10);
  static const Duration _tokenTimeout = Duration(seconds: 20);

  /// RFC 7636 PKCE verifier alphabet without `.` or `~` to avoid strict WAF/form-parser issues.
  static const String _pkceChars =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  final Random _rnd = Random.secure();

  static bool _exchangeInFlight = false;
  static AppLifecycleListener? _resumeResetListener;
  static Timer? _resumeResetTimer;

  /// Generate a random string of specified length for PKCE code challenge / state
  String _getRandomString(int length) => String.fromCharCodes(Iterable.generate(
      length, (_) => _pkceChars.codeUnitAt(_rnd.nextInt(_pkceChars.length))));

  /// Builds the properly query-encoded MAL OAuth2 authorize URI with explicit
  /// `code_challenge_method=plain` and a random `state` when omitted.
  @visibleForTesting
  Uri buildAuthorizeUri({
    required String codeChallenge,
    String? state,
  }) {
    return Uri.parse(oauthEndPoint).replace(queryParameters: {
      'response_type': 'code',
      'client_id': clientId,
      'code_challenge': codeChallenge,
      'code_challenge_method': 'plain',
      'state': state ?? _getRandomString(48),
      'redirect_uri': redirectUri,
    });
  }

  /// Creates and persists a fresh PKCE challenge + random OAuth state with timestamp.
  @visibleForTesting
  Future<Uri> startFlow() async {
    final codeChallenge = _getRandomString(64);
    final state = _getRandomString(48);
    await _savePendingFlow(codeChallenge: codeChallenge, state: state);
    return buildAuthorizeUri(codeChallenge: codeChallenge, state: state);
  }

  static void _cancelResumeReset() {
    _resumeResetTimer?.cancel();
    _resumeResetTimer = null;
    _resumeResetListener?.dispose();
    _resumeResetListener = null;
  }

  /// Clears any pending OAuth state and cancels any armed resume reset timer.
  static Future<void> clearPendingFlow() async {
    _cancelResumeReset();
    final prefs = await SharedPreferences.getInstance();
    await _clearPendingKeys(prefs);
  }

  void _armResumeReset() {
    _cancelResumeReset();
    _resumeResetListener = AppLifecycleListener(
      onResume: () {
        _resumeResetTimer?.cancel();
        _resumeResetTimer = Timer(const Duration(milliseconds: 1500), () {
          if (UserMalV2.instance.getStatus() == AuthStatus.INPROGRESS) {
            unawaited(clearPendingFlow());
            _endWithoutSignIn();
          }
          _cancelResumeReset();
        });
      },
    );
  }

  /// Handle sign-in process
  /// Returns true if sign-in is successful, false otherwise
  ///
  /// On Android, sign in opens the browser, where the user may already be signed in to MAL.
  /// With [webSession] it opens [AuthWebView] instead, the only way to store the cookies.
  Future<bool> handleSignIn({BuildContext? context, bool webSession = false}) async {
    final currentStatus = UserMalV2.instance.getStatus();

    // Prevent double-click
    if (currentStatus == AuthStatus.INPROGRESS) {
      return false;
    }

    UserMalV2.instance.setStatus(AuthStatus.INPROGRESS);
    UserMalV2.instance.notifyAccountChange();

    try {
      final success = await _oAuthSignIn(context: context, webSession: webSession);
      return success;
    } catch (e) {
      if (kDebugMode) debugPrint('MAL sign-in error: ${e.runtimeType}');
      await clearPendingFlow();
      _endWithoutSignIn();
      return false;
    }
  }

  /// A sign in that was cancelled or failed leaves the account as it was. A dead session
  /// has no tokens ([BaseUser.markNeedsReLogin] drops them), so tokens mean the account is
  /// still signed in and must not look disconnected; without tokens it is signed out.
  /// Works for the deep link too, which can come back through another [MalAuthV2].
  void _endWithoutSignIn() {
    final user = UserMalV2.instance;
    user.setStatus(
      user.accessToken != null ? AuthStatus.AUTHENTICATED : AuthStatus.UNAUTHENTICATED,
    );
    user.notifyAccountChange();
  }

  /// Main OAuth sign-in flow
  Future<bool> _oAuthSignIn({BuildContext? context, required bool webSession}) async {
    final authUri = await startFlow();
    final codeChallenge = authUri.queryParameters['code_challenge']!;
    final state = authUri.queryParameters['state']!;
    final url = authUri.toString();

    // Use flutter_web_auth_2 for desktop platforms
    if (!kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
      return await _desktopAuth(url, codeChallenge, state);
    }
    // Android: the browser (tokens only), unless the website session is wanted. The WebView
    // is also the fallback when the browser cannot be launched.
    else if (!kIsWeb && Platform.isAndroid) {
      if (webSession && context != null && context.mounted) {
        return await _webViewAuthAndroid(url, codeChallenge, state, context, allowBrowser: false);
      }
      final launched = context != null && context.mounted
          ? await _mobileAuthAndroid(authUri, codeChallenge, context)
          : await _mobileAuthAndroid(authUri, codeChallenge, null);
      if (launched) return true;
      if (context != null && context.mounted) {
        return await _webViewAuthAndroid(url, codeChallenge, state, context, allowBrowser: true);
      }
      await clearPendingFlow();
      _endWithoutSignIn();
      return false;
    }
    // Use WebView for iOS or fallback
    else {
      return await _mobileAuthFallback(url, codeChallenge, state);
    }
  }

  /// Desktop authentication using flutter_web_auth_2
  Future<bool> _desktopAuth(String url, String codeChallenge, String expectedState) async {
    try {
      if (kDebugMode) debugPrint('Starting OAuth with flutter_web_auth_2 for desktop');

      final result = await FlutterWebAuth2.authenticate(
        url: url,
        callbackUrlScheme: Constants.malCallbackScheme,
        options: const FlutterWebAuth2Options(
          useWebview: false, // Use system browser
        ),
      );

      final uri = Uri.parse(result);
      final params = uri.queryParameters;
      final code = params['code'];
      final state = params['state'];
      final error = params['error'];
      await clearPendingFlow();

      if (error == null && state == expectedState && code != null && code.isNotEmpty) {
        return await _exchangeCodeForToken(code, codeChallenge);
      } else {
        if (kDebugMode) debugPrint('Invalid or cancelled MAL OAuth callback on desktop');
        _endWithoutSignIn();
        return false;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('OAuth error on desktop (${e.runtimeType})');
      await clearPendingFlow();
      _endWithoutSignIn();
      return false;
    }
  }

  /// Android sign in inside [AuthWebView]. Returns true once the page opened (the outcome
  /// reaches the UI through [UserMalV2]); a closed page restores the previous state.
  Future<bool> _webViewAuthAndroid(
    String url,
    String codeChallenge,
    String expectedState,
    BuildContext context, {
    bool allowBrowser = true,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await AuthWebView.open(
      context,
      url: url,
      redirectPrefix: redirectUri,
      title: 'MyAnimeList',
      allowBrowser: allowBrowser,
    );
    if (result.useBrowser) {
      if (!context.mounted) {
        await clearPendingFlow();
        _endWithoutSignIn();
        return true;
      }
      final launched = await _mobileAuthAndroid(Uri.parse(url), codeChallenge, context);
      if (!launched) {
        await clearPendingFlow();
        _endWithoutSignIn();
      }
      return launched;
    }
    await clearPendingFlow();
    final params = result.callback?.queryParameters;
    final code = params?['code'];
    final state = params?['state'];
    final error = params?['error'];
    if (error != null || state != expectedState || code == null || code.isEmpty) {
      _endWithoutSignIn();
      return true;
    }
    final jar = await MalWebSession.instance.beginCapture();
    final ok = await _exchangeCodeForToken(code, codeChallenge, webSessionJar: jar);
    if (!ok) {
      MalWebSession.instance.cancelCapture();
      _endWithoutSignIn();
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(S.current.Ms_Sign_In_Failed),
        ));
    }
    return true;
  }

  /// Android authentication using Custom Tabs (matching DailyAL's `c_webview.dart`
  /// `flutter_custom_tabs_lite` LaunchOptions with `shareIdentityEnabled: true`
  /// and `prefersDefaultBrowser: true`).
  Future<bool> _mobileAuthAndroid(
    Uri url,
    String codeChallenge,
    BuildContext? context,
  ) async {
    try {
      _armResumeReset();
      Color? barColor;
      Color? onBarColor;
      if (context != null && context.mounted) {
        final scheme = Theme.of(context).colorScheme;
        barColor = scheme.surface;
        onBarColor = scheme.onSurface;
      }
      await custom_tabs_lite.launchUrl(
        url,
        options: custom_tabs_lite.LaunchOptions(
          barColor: barColor,
          onBarColor: onBarColor,
          barFixingEnabled: false,
        ),
      );

      // The callback will be handled by app_links
      return true;
    } catch (e) {
      _cancelResumeReset();
      if (kDebugMode) debugPrint('Custom Tabs error (${e.runtimeType})');
      return false;
    }
  }

  /// Fallback mobile authentication (iOS or other platforms)
  Future<bool> _mobileAuthFallback(
    String url,
    String codeChallenge,
    String expectedState,
  ) async {
    try {
      final result = await FlutterWebAuth2.authenticate(
        url: url,
        callbackUrlScheme: Constants.malCallbackScheme,
      );

      final uri = Uri.parse(result);
      final params = uri.queryParameters;
      final code = params['code'];
      final state = params['state'];
      final error = params['error'];
      await clearPendingFlow();

      if (error == null && state == expectedState && code != null && code.isNotEmpty) {
        return await _exchangeCodeForToken(code, codeChallenge);
      }
      _endWithoutSignIn();
      return false;
    } catch (e) {
      if (kDebugMode) debugPrint('Fallback auth error (${e.runtimeType})');
      await clearPendingFlow();
      _endWithoutSignIn();
      return false;
    }
  }

  /// Exchange authorization code for access token
  Future<bool> _exchangeCodeForToken(
    String code,
    String codeChallenge, {
    Map<String, String>? webSessionJar,
  }) async {
    try {
      final response = await (_http?.post ?? http.post)(
        Uri.parse(tokenEndPoint),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: {
          'grant_type': 'authorization_code',
          'code': code,
          'code_verifier': codeChallenge,
          'redirect_uri': redirectUri,
          'client_id': clientId,
          if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
        },
      ).timeout(_tokenTimeout);

      if (response.statusCode == 200) {
        final Map<String, dynamic> responseData = json.decode(response.body);
        final authResponse = AuthResponse.fromJson(responseData);

        UserMalV2.instance.setAuthResponse(authResponse);
        UserMalV2.instance.setStatus(AuthStatus.AUTHENTICATED);
        UserMalV2.instance.notifyAccountChange();

        // Fetch user profile data
        String? name;
        try {
          if (_fetchProfile != null) {
            final profile = await _fetchProfile();
            if (profile != null) {
              name = profile.name;
              UserMalV2.instance.setUserInfo(profile.name, profile.picture);
            }
          } else {
            final userProfile = await MalUser().getUserInfo();
            name = userProfile.name;
            UserMalV2.instance.setUserInfo(userProfile.name, userProfile.picture);
          }
        } catch (e) {
          if (kDebugMode) {
            debugPrint('Failed to fetch MAL user profile (${e.runtimeType})');
          }
        }

        // The WebView the user signed in with holds MAL's website cookies.
        if (webSessionJar != null) {
          MalWebClient.instance.reset();
          await MalWebSession.instance.finishCapture(webSessionJar, username: name);
        }

        return true;
      } else {
        if (kDebugMode) {
          debugPrint('MAL token exchange failed: HTTP ${response.statusCode}');
        }
        _endWithoutSignIn();
        return false;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('MAL token exchange error (${e.runtimeType})');
      }
      _endWithoutSignIn();
      return false;
    }
  }

  /// Check if sign-in callback is valid and process it.
  /// Used by app_links to handle deep link callbacks.
  ///
  /// Duplicate callbacks (while an exchange is in flight, or after the PKCE
  /// verifier has already been consumed) return `false` without touching
  /// [UserMalV2.status].
  Future<bool> checkIfSignIn(Uri? uri) async {
    if (uri == null) return false;
    if (_exchangeInFlight) return false;
    _exchangeInFlight = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final codeChallenge = prefs.getString(_challengeKey);
      final expectedState = prefs.getString(_stateKey);
      final createdAtMs = prefs.getInt(_stateCreatedAtKey);

      // Missing verifier: duplicate or stray callback. Never mutate AuthStatus.
      if (codeChallenge == null || codeChallenge.isEmpty) {
        return false;
      }

      // Remove pending keys immediately (no await between getString and remove)
      // before any token exchange so the verifier is strictly single-use.
      final removeChallenge = prefs.remove(_challengeKey);
      final removeState = prefs.remove(_stateKey);
      final removeCreatedAt = prefs.remove(_stateCreatedAtKey);
      await Future.wait([removeChallenge, removeState, removeCreatedAt]);

      _cancelResumeReset();
      if (!kIsWeb && Platform.isAndroid) {
        unawaited(custom_tabs.closeCustomTabs().catchError((_) {}));
      }

      final params = uri.queryParameters;
      final error = params['error'];
      final code = params['code'];
      final state = params['state'];
      final expired = createdAtMs == null ||
          _now().millisecondsSinceEpoch - createdAtMs > stateTtl.inMilliseconds;

      if (expired ||
          error != null ||
          expectedState == null ||
          expectedState.isEmpty ||
          state != expectedState ||
          code == null ||
          code.isEmpty) {
        _endWithoutSignIn();
        return false;
      }

      return await _exchangeCodeForToken(code, codeChallenge);
    } finally {
      _exchangeInFlight = false;
    }
  }

  Future<void> _savePendingFlow({
    required String codeChallenge,
    required String state,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_challengeKey, codeChallenge);
    await prefs.setString(_stateKey, state);
    await prefs.setInt(_stateCreatedAtKey, _now().millisecondsSinceEpoch);
  }

  static Future<void> _clearPendingKeys(SharedPreferences prefs) async {
    final removeChallenge = prefs.remove(_challengeKey);
    final removeState = prefs.remove(_stateKey);
    final removeCreatedAt = prefs.remove(_stateCreatedAtKey);
    await Future.wait([removeChallenge, removeState, removeCreatedAt]);
  }

  /// Sign out: tokens, website session, web store, and pending flow go together.
  Future<void> signOut() async {
    UserMalV2.instance.clear();
    MalWebClient.instance.reset();
    await MalWebSession.instance.clear(webView: true);
    await MalWebStore.instance.load(null);
    await clearPendingFlow();
  }
}
