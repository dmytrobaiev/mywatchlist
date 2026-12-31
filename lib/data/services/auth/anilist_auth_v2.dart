import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_custom_tabs/flutter_custom_tabs.dart' as custom_tabs;
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/data/services/auth/anilist_authresp.dart';
import 'package:mywatchlist/data/services/api/Anilist/anilist_user.dart';
import 'package:mywatchlist/data/services/user/user_anilist_v2.dart';
import 'package:mywatchlist/data/services/user/base_user.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Enhanced AniList authentication with Custom Tabs (mobile) and flutter_web_auth_2 (desktop)
/// Based on MalAuthV2 implementation
class AnilistAuthV2 {
  AnilistAuthV2({
    http.Client? httpClient,
    DateTime Function()? now,
    Future<({String name, String avatarUrl})?> Function()? fetchProfile,
  })  : _http = httpClient,
        _now = now ?? DateTime.now,
        _fetchProfile = fetchProfile;

  final http.Client? _http;
  final DateTime Function() _now;
  final Future<({String name, String avatarUrl})?> Function()? _fetchProfile;

  final String clientId = Constants.anilistClientId.trim();
  final String clientSecret = Constants.anilistClientSecret.trim();
  final String redirectUri = Constants.anilistRedirectUri;
  final String oauthEndPoint = Constants.anilistOAuthEndPoint;
  final String tokenEndPoint = Constants.anilistTokenEndPoint;

  static const String _stateKey = 'anilist_oauth_state';
  static const String _stateCreatedAtKey = 'anilist_oauth_state_created_at';
  static const Duration stateTtl = Duration(minutes: 10);
  static const Duration _tokenTimeout = Duration(seconds: 20);

  static const String _stateChars =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  final Random _rnd = Random.secure();

  static bool _exchangeInFlight = false;
  static AppLifecycleListener? _resumeResetListener;
  static Timer? _resumeResetTimer;

  /// Generate a random URL-safe state token
  String _getRandomString(int length) => String.fromCharCodes(Iterable.generate(
      length, (_) => _stateChars.codeUnitAt(_rnd.nextInt(_stateChars.length))));

  /// Starts a new AniList OAuth flow, persisting the random state and creation time.
  @visibleForTesting
  Future<Uri> startFlow() async {
    final state = _getRandomString(64);
    await _saveState(state);
    return Uri.parse(oauthEndPoint).replace(queryParameters: {
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'response_type': 'code',
      'state': state,
    });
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
    await _clearStateKeys(prefs);
  }

  void _armResumeReset() {
    _cancelResumeReset();
    _resumeResetListener = AppLifecycleListener(
      onResume: () {
        _resumeResetTimer?.cancel();
        _resumeResetTimer = Timer(const Duration(milliseconds: 1500), () {
          if (UserAnilistV2.instance.getStatus() == AuthStatus.INPROGRESS) {
            unawaited(clearPendingFlow());
            _endWithoutSignIn();
          }
          _cancelResumeReset();
        });
      },
    );
  }

  /// Preserves an already-live session on cancel/failure; otherwise unauthenticated.
  void _endWithoutSignIn() {
    final user = UserAnilistV2.instance;
    user.setStatus(
      user.accessToken != null
          ? AuthStatus.AUTHENTICATED
          : AuthStatus.UNAUTHENTICATED,
    );
    user.notifyAccountChange();
  }

  /// Handle sign-in process
  /// Returns true if sign-in is successful, false otherwise
  Future<bool> handleSignIn({BuildContext? context}) async {
    final currentStatus = UserAnilistV2.instance.getStatus();

    // Prevent double-click
    if (currentStatus == AuthStatus.INPROGRESS) {
      return false;
    }

    UserAnilistV2.instance.setStatus(AuthStatus.INPROGRESS);
    UserAnilistV2.instance.notifyAccountChange();

    try {
      final success = await _oAuthSignIn(context: context);
      return success;
    } catch (e) {
      if (kDebugMode) debugPrint('AniList sign-in error (${e.runtimeType})');
      await clearPendingFlow();
      _endWithoutSignIn();
      return false;
    }
  }

  /// Main OAuth sign-in flow
  Future<bool> _oAuthSignIn({BuildContext? context}) async {
    final authUri = await startFlow();
    final state = authUri.queryParameters['state']!;
    final url = authUri.toString();

    // Use flutter_web_auth_2 for desktop platforms
    if (!kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
      return await _desktopAuth(url, state);
    }
    // Use Custom Tabs for Android
    else if (!kIsWeb && Platform.isAndroid) {
      if (context != null && context.mounted) {
        return await _mobileAuthAndroid(authUri, state, context);
      }
      return await _mobileAuthAndroid(authUri, state, null);
    }
    // Use WebView for iOS or fallback
    else {
      return await _mobileAuthFallback(url, state);
    }
  }

  /// Desktop authentication using flutter_web_auth_2
  Future<bool> _desktopAuth(String url, String expectedState) async {
    try {
      if (kDebugMode) {
        debugPrint('Starting AniList OAuth with flutter_web_auth_2 for desktop');
      }

      final result = await FlutterWebAuth2.authenticate(
        url: url,
        callbackUrlScheme: Constants.anilistCallbackScheme,
        options: const FlutterWebAuth2Options(
          useWebview: false, // Use system browser
        ),
      );

      final uri = Uri.parse(result);
      final params = uri.queryParameters;
      final code = params['code'];
      final returnedState = params['state'];
      final error = params['error'];
      await clearPendingFlow();

      if (error == null &&
          returnedState == expectedState &&
          code != null &&
          code.isNotEmpty) {
        return await _exchangeCodeForToken(code);
      } else {
        if (kDebugMode) {
          debugPrint('Invalid or cancelled AniList OAuth callback on desktop');
        }
        _endWithoutSignIn();
        return false;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('AniList OAuth error on desktop (${e.runtimeType})');
      }
      await clearPendingFlow();
      _endWithoutSignIn();
      return false;
    }
  }

  /// Android authentication using Custom Tabs
  Future<bool> _mobileAuthAndroid(
    Uri url,
    String state,
    BuildContext? context,
  ) async {
    try {
      _armResumeReset();
      // Launch Custom Tabs with theme colors
      await custom_tabs.launchUrl(
        url,
        customTabsOptions: custom_tabs.CustomTabsOptions(
          colorSchemes: context != null && context.mounted
              ? custom_tabs.CustomTabsColorSchemes.defaults(
                  toolbarColor: Theme.of(context).colorScheme.surface,
                )
              : null,
          shareState: custom_tabs.CustomTabsShareState.off,
          urlBarHidingEnabled: true,
          showTitle: true,
        ),
        safariVCOptions: custom_tabs.SafariViewControllerOptions(
          preferredBarTintColor: context != null && context.mounted
              ? Theme.of(context).colorScheme.surface
              : null,
          preferredControlTintColor: context != null && context.mounted
              ? Theme.of(context).colorScheme.primary
              : null,
          barCollapsingEnabled: true,
        ),
      );

      // The callback will be handled by app_links
      return true;
    } catch (e) {
      await clearPendingFlow();
      if (kDebugMode) {
        debugPrint('AniList Custom Tabs error (${e.runtimeType})');
      }
      _endWithoutSignIn();
      return false;
    }
  }

  /// Fallback mobile authentication (iOS or other platforms)
  Future<bool> _mobileAuthFallback(String url, String expectedState) async {
    try {
      final result = await FlutterWebAuth2.authenticate(
        url: url,
        callbackUrlScheme: Constants.anilistCallbackScheme,
      );

      final uri = Uri.parse(result);
      final params = uri.queryParameters;
      final code = params['code'];
      final returnedState = params['state'];
      final error = params['error'];
      await clearPendingFlow();

      if (error == null &&
          returnedState == expectedState &&
          code != null &&
          code.isNotEmpty) {
        return await _exchangeCodeForToken(code);
      }
      _endWithoutSignIn();
      return false;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('AniList fallback auth error (${e.runtimeType})');
      }
      await clearPendingFlow();
      _endWithoutSignIn();
      return false;
    }
  }

  /// Exchange authorization code for access token
  Future<bool> _exchangeCodeForToken(String code) async {
    try {
      final response = await (_http?.post ?? http.post)(
        Uri.parse(tokenEndPoint),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode({
          'grant_type': 'authorization_code',
          'client_id': clientId,
          if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
          'redirect_uri': redirectUri,
          'code': code,
        }),
      ).timeout(_tokenTimeout);

      if (response.statusCode == 200) {
        final Map<String, dynamic> responseData = json.decode(response.body);
        final authResponse = AnilistAuthResponse.fromJson(responseData);

        UserAnilistV2.instance.setAuthResponse(authResponse);
        UserAnilistV2.instance.setStatus(AuthStatus.AUTHENTICATED);
        UserAnilistV2.instance.notifyAccountChange();

        // Fetch user profile data
        try {
          if (_fetchProfile != null) {
            final profile = await _fetchProfile();
            if (profile != null) {
              UserAnilistV2.instance.setUserInfo(profile.name, profile.avatarUrl);
            }
          } else {
            final userProfile = await AnilistUser().getUserInfo();
            UserAnilistV2.instance.setUserInfo(userProfile.name, userProfile.avatarUrl);
          }
        } catch (e) {
          if (kDebugMode) {
            debugPrint('Failed to fetch AniList user profile (${e.runtimeType})');
          }
        }

        return true;
      } else {
        if (kDebugMode) {
          debugPrint('AniList token exchange failed: HTTP ${response.statusCode}');
        }
        _endWithoutSignIn();
        return false;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error exchanging AniList code for token (${e.runtimeType})');
      }
      _endWithoutSignIn();
      return false;
    }
  }

  /// Check if sign-in callback is valid and process it.
  /// Used by app_links to handle deep link callbacks.
  ///
  /// AniList has no PKCE: verifying `state` against the stored single-use
  /// token (with a 10-minute TTL) is the primary defense against login fixation.
  Future<bool> checkIfSignIn(Uri? uri) async {
    if (uri == null) return false;
    if (_exchangeInFlight) return false;
    _exchangeInFlight = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final storedState = prefs.getString(_stateKey);
      final createdAtMs = prefs.getInt(_stateCreatedAtKey);

      // Missing state: duplicate or stray callback. Never mutate AuthStatus.
      if (storedState == null || storedState.isEmpty) {
        return false;
      }

      // Immediately remove stored state (no await between getString and remove)
      // before any token exchange so the state is strictly single-use.
      final removeState = prefs.remove(_stateKey);
      final removeCreatedAt = prefs.remove(_stateCreatedAtKey);
      await Future.wait([removeState, removeCreatedAt]);

      _cancelResumeReset();
      if (!kIsWeb && Platform.isAndroid) {
        unawaited(custom_tabs.closeCustomTabs().catchError((_) {}));
      }

      final params = uri.queryParameters;
      final error = params['error'];
      final code = params['code'];
      final returnedState = params['state'];
      final expired = createdAtMs == null ||
          _now().millisecondsSinceEpoch - createdAtMs > stateTtl.inMilliseconds;

      if (expired ||
          error != null ||
          returnedState != storedState ||
          code == null ||
          code.isEmpty) {
        _endWithoutSignIn();
        return false;
      }

      return await _exchangeCodeForToken(code);
    } finally {
      _exchangeInFlight = false;
    }
  }

  /// Save state and creation timestamp to SharedPreferences
  Future<void> _saveState(String state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_stateKey, state);
    await prefs.setInt(_stateCreatedAtKey, _now().millisecondsSinceEpoch);
  }

  static Future<void> _clearStateKeys(SharedPreferences prefs) async {
    final removeState = prefs.remove(_stateKey);
    final removeCreatedAt = prefs.remove(_stateCreatedAtKey);
    await Future.wait([removeState, removeCreatedAt]);
  }

  /// Sign out
  Future<void> signOut() async {
    UserAnilistV2.instance.clear();
    await clearPendingFlow();
  }
}
