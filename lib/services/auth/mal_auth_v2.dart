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
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/MAL/web/mal_web_client.dart';
import 'package:mywatchlist/services/auth/auth_webview.dart';
import 'package:mywatchlist/services/auth/mal_authresp.dart';
import 'package:mywatchlist/services/auth/mal_web_session.dart';
import 'package:mywatchlist/services/api/MAL/mal_user.dart';
import 'package:mywatchlist/user/user_mal_v2.dart';
import 'package:mywatchlist/user/base_user.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// MAL sign in. On Android it opens the browser (tokens only). With `webSession` it runs in
/// the in-app [AuthWebView]: when the OAuth redirect arrives, that WebView holds MAL's website
/// cookies, which [MalWebSession] stores next to the tokens (comments and other website
/// features). Desktop uses flutter_web_auth_2.
class MalAuthV2 {
  /// [httpClient] replaces the network for the token exchange (tests only).
  MalAuthV2({http.Client? httpClient}) : _http = httpClient;

  final http.Client? _http;

  final String clientId = Constants.malclientId.trim();
  final String clientSecret = Constants.malClientSecret.trim();
  final String redirectUri = Constants.malredirectUri;
  final String oauthEndPoint = Constants.maloauthEndPoint;
  final String tokenEndPoint = Constants.maltokenEndPoint;

  /// RFC 7636 PKCE verifier alphabet without `.` or `~` to avoid strict WAF/form-parser issues.
  static const String _pkceChars =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  final Random _rnd = Random.secure();

  static AppLifecycleListener? _resumeResetListener;
  static Timer? _resumeResetTimer;

  /// Generate a random string of specified length for PKCE code challenge
  String _getRandomString(int length) => String.fromCharCodes(Iterable.generate(
      length, (_) => _pkceChars.codeUnitAt(_rnd.nextInt(_pkceChars.length))));

  /// Builds the properly query-encoded MAL OAuth2 authorize URI with explicit
  /// `code_challenge_method=plain`.
  @visibleForTesting
  Uri buildAuthorizeUri({
    required String codeChallenge,
    String state = 'OAuthLogin',
  }) {
    return Uri.parse(oauthEndPoint).replace(queryParameters: {
      'response_type': 'code',
      'client_id': clientId,
      'code_challenge': codeChallenge,
      'code_challenge_method': 'plain',
      'state': state,
      'redirect_uri': redirectUri,
    });
  }

  static void _cancelResumeReset() {
    _resumeResetTimer?.cancel();
    _resumeResetTimer = null;
    _resumeResetListener?.dispose();
    _resumeResetListener = null;
  }

  void _armResumeReset() {
    _cancelResumeReset();
    _resumeResetListener = AppLifecycleListener(
      onResume: () {
        _resumeResetTimer?.cancel();
        _resumeResetTimer = Timer(const Duration(milliseconds: 1500), () {
          if (UserMalV2.instance.getStatus() == AuthStatus.INPROGRESS) {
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
      debugPrint('MAL sign-in error: ${e.runtimeType}');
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
    // Generate and cache PKCE code verifier/challenge (64 url-safe chars)
    final codeChallenge = _getRandomString(64);
    await _saveChallengeCode(codeChallenge);

    // Build properly percent-encoded OAuth URL
    final authUri = buildAuthorizeUri(codeChallenge: codeChallenge);
    final url = authUri.toString();

    // Use flutter_web_auth_2 for desktop platforms
    if (!kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
      return await _desktopAuth(url, codeChallenge);
    }
    // Android: the browser (tokens only), unless the website session is wanted. The WebView
    // is also the fallback when the browser cannot be launched.
    else if (!kIsWeb && Platform.isAndroid) {
      if (webSession && context != null && context.mounted) {
        return await _webViewAuthAndroid(url, codeChallenge, context, allowBrowser: false);
      }
      final launched = context != null && context.mounted
          ? await _mobileAuthAndroid(authUri, codeChallenge, context)
          : await _mobileAuthAndroid(authUri, codeChallenge, null);
      if (launched) return true;
      if (context != null && context.mounted) {
        return await _webViewAuthAndroid(url, codeChallenge, context, allowBrowser: true);
      }
      _endWithoutSignIn();
      return false;
    }
    // Use WebView for iOS or fallback
    else {
      return await _mobileAuthFallback(url, codeChallenge);
    }
  }

  /// Desktop authentication using flutter_web_auth_2
  Future<bool> _desktopAuth(String url, String codeChallenge) async {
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
      final code = uri.queryParameters['code'];

      if (code != null) {
        return await _exchangeCodeForToken(code, codeChallenge);
      } else {
        if (kDebugMode) debugPrint('No code received from OAuth callback');
        _endWithoutSignIn();
        return false;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('OAuth error on desktop: $e');
      _endWithoutSignIn();
      return false;
    }
  }

  /// Android sign in inside [AuthWebView]. Returns true once the page opened (the outcome
  /// reaches the UI through [UserMalV2]); a closed page restores the previous state.
  Future<bool> _webViewAuthAndroid(
    String url,
    String codeChallenge,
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
        _endWithoutSignIn();
        return true;
      }
      final launched = await _mobileAuthAndroid(Uri.parse(url), codeChallenge, context);
      if (!launched) _endWithoutSignIn();
      return launched;
    }
    final code = result.callback?.queryParameters['code'];
    if (code == null) {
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
      if (kDebugMode) debugPrint('Custom Tabs error: $e');
      return false;
    }
  }

  /// Fallback mobile authentication (iOS or other platforms)
  Future<bool> _mobileAuthFallback(String url, String codeChallenge) async {
    try {
      final result = await FlutterWebAuth2.authenticate(
        url: url,
        callbackUrlScheme: Constants.malCallbackScheme,
      );

      final uri = Uri.parse(result);
      final code = uri.queryParameters['code'];

      if (code != null) {
        return await _exchangeCodeForToken(code, codeChallenge);
      }
      return false;
    } catch (e) {
      if (kDebugMode) debugPrint('Fallback auth error: $e');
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
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> responseData = json.decode(response.body);
        final authResponse = AuthResponse.fromJson(responseData);

        UserMalV2.instance.setAuthResponse(authResponse);
        UserMalV2.instance.setStatus(AuthStatus.AUTHENTICATED);
        UserMalV2.instance.notifyAccountChange();

        // Fetch user profile data
        String? name;
        try {
          final userProfile = await MalUser().getUserInfo();
          name = userProfile.name;
          UserMalV2.instance.setUserInfo(userProfile.name, userProfile.picture);
        } catch (e) {
          debugPrint('Failed to fetch MAL user profile: ${e.runtimeType}');
        }

        // The WebView the user signed in with holds MAL's website cookies.
        if (webSessionJar != null) {
          MalWebClient.instance.reset();
          await MalWebSession.instance.finishCapture(webSessionJar, username: name);
        }

        // Clear cached code challenge
        await _clearChallengeCode();

        return true;
      } else {
        debugPrint('MAL token exchange failed: ${response.statusCode}');
        _endWithoutSignIn();
        return false;
      }
    } catch (e) {
      debugPrint('MAL token exchange error: ${e.runtimeType}');
      _endWithoutSignIn();
      return false;
    }
  }

  /// Check if sign-in callback is valid and process it
  /// Used by app_links to handle deep link callbacks
  Future<bool> checkIfSignIn(Uri? uri) async {
    _cancelResumeReset();
    final code = uri?.queryParameters['code'];
    if (code != null) {
      if (!kIsWeb && Platform.isAndroid) {
        unawaited(custom_tabs.closeCustomTabs().catchError((_) {}));
      }
      final codeChallenge = await _getChallengeCode();
      if (codeChallenge != null) {
        return await _exchangeCodeForToken(code, codeChallenge);
      }
    }
    _endWithoutSignIn();
    return false;
  }

  /// Save code challenge to SharedPreferences
  Future<void> _saveChallengeCode(String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mal_code_challenge', code);
  }

  /// Get code challenge from SharedPreferences
  Future<String?> _getChallengeCode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('mal_code_challenge');
  }

  /// Clear code challenge from SharedPreferences
  Future<void> _clearChallengeCode() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('mal_code_challenge');
  }

  /// Sign out: tokens and the website session go together.
  Future<void> signOut() async {
    UserMalV2.instance.clear();
    MalWebClient.instance.reset();
    await MalWebSession.instance.clear();
    await _clearChallengeCode();
  }
}
