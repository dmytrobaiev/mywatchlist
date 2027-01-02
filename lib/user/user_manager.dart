import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/user/base_user.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_mal_v2.dart';
import 'package:mywatchlist/user/user_anilist_v2.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The signed-in users of MyAnimeList, AniList, Kitsu and Simkl, and the active tracker.
/// Notifies whenever any of them changes.
class UserManager with ChangeNotifier {
  static final UserManager _instance = UserManager._internal();

  factory UserManager() {
    return _instance;
  }

  UserManager._internal() {
    for (final user in <BaseUser>[mal, anilist, kitsu, simkl]) {
      user.addListener(notifyListeners);
    }
  }

  static UserManager get instance => _instance;

  final UserMalV2 mal = UserMalV2.instance;
  final UserAnilistV2 anilist = UserAnilistV2.instance;
  final UserKitsuV2 kitsu = UserKitsuV2.instance;
  final UserSimklV2 simkl = UserSimklV2.instance;

  AccountType _currentTracker = AccountType.none;

  AccountType get currentTracker => _currentTracker;

  BaseUser? getUserByTracker(AccountType tracker) {
    switch (tracker) {
      case AccountType.myanimelist:
        return mal;
      case AccountType.anilist:
        return anilist;
      case AccountType.kitsu:
        return kitsu;
      case AccountType.simkl:
        return simkl;
      case AccountType.none:
        return null;
    }
  }

  bool isAuthenticated(AccountType tracker) {
    final user = getUserByTracker(tracker);
    return user?.status == AuthStatus.AUTHENTICATED;
  }

  List<AccountType> get authenticatedTrackers {
    final List<AccountType> authenticated = [];
    if (isAuthenticated(AccountType.myanimelist)) {
      authenticated.add(AccountType.myanimelist);
    }
    if (isAuthenticated(AccountType.anilist)) {
      authenticated.add(AccountType.anilist);
    }
    if (isAuthenticated(AccountType.kitsu)) {
      authenticated.add(AccountType.kitsu);
    }
    if (isAuthenticated(AccountType.simkl)) {
      authenticated.add(AccountType.simkl);
    }
    return authenticated;
  }

  Future<void> setCurrentTracker(AccountType tracker) async {
    if (_currentTracker == tracker) return;

    _currentTracker = tracker;
    await _saveCurrentTracker();
    notifyListeners();
  }

  Future<void> loadCurrentTracker() async {
    final prefs = await SharedPreferences.getInstance();
    final trackerString = prefs.getString('current_tracker');
    if (trackerString != null) {
      try {
        _currentTracker = AccountType.values.firstWhere(
          (e) => e.toString() == trackerString,
          orElse: () => AccountType.none,
        );
      } catch (e) {
        _currentTracker = AccountType.none;
      }
    }
    notifyListeners();
  }

  Future<void> _saveCurrentTracker() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('current_tracker', _currentTracker.toString());
  }

  /// Refresh, before it is used, every token that is about to expire.
  /// Each tracker is handled on its own: one failure never blocks the others.
  Future<void> refreshExpiringTokens() async {
    await Future.wait(
      <BaseUser>[mal, anilist, kitsu, simkl].map((user) async {
        try {
          if (user.status == AuthStatus.AUTHENTICATED) {
            await user.ensureFreshToken();
          }
        } catch (_) {
          // Transient failure: the 401 path retries on the first request.
        }
      }),
    );
  }

  /// Users whose session died (refresh rejected, 401 without refresh token).
  List<AccountType> get trackersNeedingReLogin => [
        for (final t in const [
          AccountType.myanimelist,
          AccountType.anilist,
          AccountType.kitsu,
          AccountType.simkl,
        ])
          if (getUserByTracker(t)?.needsReLogin ?? false) t,
      ];

  /// Loads every user and the active tracker from storage.
  Future<void> initializeAllUsers() async {
    await mal.loadFromPreferences();
    await anilist.loadFromPreferences();
    await kitsu.loadFromPreferences();
    await simkl.loadFromPreferences();

    await loadCurrentTracker();

    // Renew stale tokens in the background so the first request is clean.
    unawaited(refreshExpiringTokens());
  }

  Future<void> signOut(AccountType tracker) async {
    final user = getUserByTracker(tracker);
    if (user != null) {
      user.clear();
      SessionScopedCaches.clearFor(tracker);

      // If signing out from current tracker, reset to none
      if (_currentTracker == tracker) {
        await setCurrentTracker(AccountType.none);
      }

      notifyListeners();
    }
  }

  String? getUsername(AccountType tracker) {
    return getUserByTracker(tracker)?.username;
  }

  String? getProfileImage(AccountType tracker) {
    return getUserByTracker(tracker)?.profileImage;
  }

  /// Refresh the token of a given tracker (not only the active one).
  Future<bool> refreshToken(AccountType tracker) async {
    final user = getUserByTracker(tracker);
    if (user == null) return false;
    return await user.refreshAccessToken();
  }
}
