import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted set of lowercased usernames whose reviews are marked blocked.
class BlockedReviewers extends ChangeNotifier {
  BlockedReviewers._();

  static final BlockedReviewers instance = BlockedReviewers._();
  static const String _prefsKey = 'blocked_review_users_v1';

  final Set<String> _blocked = {};
  bool _loaded = false;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_prefsKey);
      if (saved != null && saved.isNotEmpty) {
        _blocked.addAll(saved.map((u) => u.toLowerCase()));
        notifyListeners();
      }
    } catch (_) {
      // Ignore storage errors in tests / restricted environments.
    }
  }

  bool isBlocked(String? username) {
    final clean = username?.trim().toLowerCase();
    if (clean == null || clean.isEmpty) return false;
    return _blocked.contains(clean);
  }

  Future<void> block(String username) async {
    final clean = username.trim().toLowerCase();
    if (clean.isEmpty) return;
    if (!_blocked.add(clean)) return;
    notifyListeners();
    unawaited(_persist());
  }

  Future<void> unblock(String username) async {
    final clean = username.trim().toLowerCase();
    if (clean.isEmpty) return;
    if (!_blocked.remove(clean)) return;
    notifyListeners();
    unawaited(_persist());
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsKey, _blocked.toList()..sort());
    } catch (_) {
      // Ignore storage errors in tests / restricted environments.
    }
  }

  @visibleForTesting
  void resetForTest() {
    _blocked.clear();
    _loaded = false;
    notifyListeners();
  }
}

/// Session-scoped set of spoiler reviews the user has already tapped to reveal
/// (shared between compact preview cards and the full review sheet so revealing
/// once never asks a second time).
class RevealedReviewSpoilers extends ChangeNotifier {
  RevealedReviewSpoilers._();

  static final RevealedReviewSpoilers instance = RevealedReviewSpoilers._();
  final Set<String> _revealed = {};

  static String keyFor(AnimeReview review) {
    final id = review.malId;
    if (id != null && id > 0) return 'id:$id';
    return '${review.user?.username ?? ''}|${review.date ?? ''}|${review.review?.length ?? 0}';
  }

  bool isRevealed(AnimeReview review) => _revealed.contains(keyFor(review));

  void reveal(AnimeReview review) {
    if (_revealed.add(keyFor(review))) {
      notifyListeners();
    }
  }

  @visibleForTesting
  void resetForTest() {
    _revealed.clear();
    notifyListeners();
  }
}
