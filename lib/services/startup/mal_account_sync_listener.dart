import 'dart:async';

import 'package:flutter/foundation.dart';

/// Deduplicates `UserManager` change notifications so MAL-scoped background
/// loaders (`MalWebStore.load` and `ListStatusSync.syncIfDue`) run only when
/// the MAL account's authentication status or username actually changes,
/// instead of firing on every unrelated tracker notification.
class MalAccountSyncListener {
  MalAccountSyncListener({
    required bool Function() readMalAuthenticated,
    required String? Function() readMalUsername,
    required Future<void> Function(String? username) loadWebStore,
    required Future<void> Function() syncListStatus,
  })  : _readMalAuthenticated = readMalAuthenticated,
        _readMalUsername = readMalUsername,
        _loadWebStore = loadWebStore,
        _syncListStatus = syncListStatus,
        _lastAuthenticated = readMalAuthenticated(),
        _lastUsername = _normalize(readMalUsername());

  final bool Function() _readMalAuthenticated;
  final String? Function() _readMalUsername;
  final Future<void> Function(String? username) _loadWebStore;
  final Future<void> Function() _syncListStatus;

  bool _lastAuthenticated;
  String? _lastUsername;
  Listenable? _attachedTo;

  static String? _normalize(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// Subscribes to [source] once; subsequent notifications trigger callbacks
  /// only when MAL auth status or normalized username transitions.
  void attach(Listenable source) {
    if (identical(_attachedTo, source)) return;
    detach();
    _attachedTo = source;
    source.addListener(onChanged);
  }

  void detach() {
    _attachedTo?.removeListener(onChanged);
    _attachedTo = null;
  }

  /// Evaluates current MAL session state and invokes only affected callbacks.
  void onChanged() {
    final authenticated = _readMalAuthenticated();
    final username = _normalize(_readMalUsername());

    final authChanged = authenticated != _lastAuthenticated;
    final usernameChanged = username != _lastUsername;
    if (!authChanged && !usernameChanged) return;

    _lastAuthenticated = authenticated;
    _lastUsername = username;

    if (usernameChanged) {
      unawaited(_loadWebStore(username));
    }
    if (authChanged || usernameChanged) {
      unawaited(_syncListStatus());
    }
  }
}
