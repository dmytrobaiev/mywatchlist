import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

/// App-wide debounced connectivity monitor (`ChangeNotifier` + reconnect stream).
///
/// Debounces transient offline blips (e.g. Wi-Fi <-> cellular handoff) before
/// displaying `OfflineBar`, while marking reconnect immediately so queued
/// writes drain without delay.
class ConnectivityMonitor extends ChangeNotifier {
  ConnectivityMonitor({
    Stream<List<ConnectivityResult>>? stream,
    Future<List<ConnectivityResult>> Function()? checkInitial,
    this.offlineDebounce = const Duration(milliseconds: 800),
  })  : _streamOverride = stream,
        _checkInitialOverride = checkInitial;

  static ConnectivityMonitor instance = ConnectivityMonitor();

  final Stream<List<ConnectivityResult>>? _streamOverride;
  final Future<List<ConnectivityResult>> Function()? _checkInitialOverride;
  final Duration offlineDebounce;

  final StreamController<void> _reconnectController =
      StreamController<void>.broadcast();

  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _offlineTimer;
  bool _started = false;
  bool _isOffline = false;
  bool _disposed = false;

  /// True when the device has no active network interface.
  bool get isOffline => _isOffline;

  /// Emits whenever the device transitions from offline back to online.
  Stream<void> get onReconnect => _reconnectController.stream;

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;

    try {
      final initial = _checkInitialOverride != null
          ? await _checkInitialOverride()
          : await Connectivity().checkConnectivity();
      _applyResults(initial, immediate: true);
    } catch (_) {
      // Plugin unavailable (e.g. desktop/tests without channel) -> assume online.
    }

    final stream = _streamOverride ?? Connectivity().onConnectivityChanged;
    _sub = stream.listen(
      (results) => _applyResults(results, immediate: false),
      onError: (_) {},
    );
  }

  void _applyResults(List<ConnectivityResult> results, {required bool immediate}) {
    if (_disposed) return;
    final offlineNow =
        results.isEmpty || results.every((r) => r == ConnectivityResult.none);

    if (!offlineNow) {
      _offlineTimer?.cancel();
      _offlineTimer = null;
      final wasOffline = _isOffline;
      if (wasOffline) {
        _isOffline = false;
        notifyListeners();
        if (!_reconnectController.isClosed) {
          _reconnectController.add(null);
        }
      }
      return;
    }

    if (_isOffline) return;
    if (immediate || offlineDebounce <= Duration.zero) {
      _offlineTimer?.cancel();
      _offlineTimer = null;
      _isOffline = true;
      notifyListeners();
      return;
    }

    _offlineTimer?.cancel();
    _offlineTimer = Timer(offlineDebounce, () {
      _offlineTimer = null;
      if (_disposed || _isOffline) return;
      _isOffline = true;
      notifyListeners();
    });
  }

  /// Directly overrides offline state in widget tests.
  @visibleForTesting
  void setOfflineForTest(bool offline) {
    _offlineTimer?.cancel();
    _offlineTimer = null;
    final wasOffline = _isOffline;
    if (wasOffline == offline) return;
    _isOffline = offline;
    notifyListeners();
    if (wasOffline && !offline && !_reconnectController.isClosed) {
      _reconnectController.add(null);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _offlineTimer?.cancel();
    unawaited(_sub?.cancel());
    unawaited(_reconnectController.close());
    super.dispose();
  }
}
