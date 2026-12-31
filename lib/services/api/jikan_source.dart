import 'dart:async';
import 'dart:io' show Platform;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The server answering the app's catalogue requests.
enum DataSource {
  jikan,
  tenrai;

  /// Brand name of the server (never translated).
  String get label => switch (this) {
        DataSource.jikan => 'Jikan',
        DataSource.tenrai => 'Tenrai',
      };
}

/// How long Tenrai stays muted after it did not answer (settings choices).
enum JikanMuteDuration {
  nextAppOpen(null),
  oneHour(Duration(hours: 1)),
  oneDay(Duration(days: 1));

  const JikanMuteDuration(this.duration);

  /// Timed mute duration, or `null` for session-only ([nextAppOpen]).
  final Duration? duration;

  static const JikanMuteDuration fallback = JikanMuteDuration.nextAppOpen;

  static JikanMuteDuration byName(String? name) =>
      values.where((d) => d.name == name).firstOrNull ?? fallback;
}

enum _ProbeOutcome { up, serverError, networkError }

/// Which server answers the app's catalogue requests: ONE at a time, never both.
///
/// Tenrai (`api.tenrai.org/v1`) is the primary source for all catalogue routes
/// (higher free rate limit, native Jikan v4 schema, richer payloads, and real
/// page totals). `jikan-edge` (`jikan.lucashdo.com/v1`) is the automatic
/// fallback when Tenrai is unavailable, and also serves endpoints Tenrai lacks
/// (`/users`, `/clubs`, `/watch`, `/userupdates`, non-episode `/forum`).
///
/// [start] (called once from `main`, not awaited) picks the session source:
/// while Tenrai is muted (date saved in preferences) `jikan-edge` is used
/// without probing Tenrai; otherwise one light Tenrai request ([probe],
/// [probeTimeout]) decides: an answer keeps Tenrai, while a timeout, network
/// error, or 5xx selects `jikan-edge` and mutes Tenrai for [muteDuration].
/// Requests wait for that choice through [ready] (at most [readyTimeout]).
///
/// A [JikanSource] that was never [start]ed uses Tenrai and does not wait.
class JikanSource extends ChangeNotifier {
  JikanSource({
    TenraiClient? tenrai,
    this.probeTimeout = const Duration(seconds: 4),
    this.readyTimeout = const Duration(seconds: 5),
    Future<bool> Function()? probe,
    http.Client? probeClient,
    Future<bool> Function()? hasConnectivity,
    Future<bool> Function()? internetReachable,
    DateTime Function()? now,
  })  : _tenrai = tenrai,
        _probe = probe,
        _probeClient = probeClient,
        _hasConnectivityOverride = hasConnectivity,
        _internetReachableOverride = internetReachable,
        _now = now ?? DateTime.now;

  /// The selector used by the app's [JikanClient.instance].
  static JikanSource instance = JikanSource();

  /// `jikan-edge` base URL (no trailing slash).
  static const String jikanBase = 'https://jikan.lucashdo.com/v1';
  static const String jikanHost = 'jikan.lucashdo.com';
  static const String legacyJikanHost = 'api.jikan.moe';

  /// Tenrai base URL (no trailing slash).
  static const String tenraiBase = TenraiClient.baseUrl;

  /// The light request of the launch probe (a small, cached Tenrai answer).
  static final Uri probeUrl = Uri.parse('$tenraiBase/genres/anime?filter=demographics');

  /// Lightweight reachability check used to distinguish offline devices from a
  /// Tenrai-specific outage before muting Tenrai.
  static final Uri reachabilityProbeUrl = Uri.parse('$jikanBase/anime/1');

  /// Preference keys (device settings, not tracker-scoped).
  static const String mutedUntilKey = 'data_source_tenrai_muted_until_v1';
  static const String mutedSinceKey = 'data_source_tenrai_muted_since_v1';
  static const String muteDurationKey = 'data_source_jikan_mute_duration_v1';

  final TenraiClient? _tenrai;
  final Future<bool> Function()? _probe;
  final http.Client? _probeClient;
  final Future<bool> Function()? _hasConnectivityOverride;
  final Future<bool> Function()? _internetReachableOverride;
  final DateTime Function() _now;

  /// Longest wait for the probe's answer.
  final Duration probeTimeout;

  /// Longest wait of a request for the launch choice.
  final Duration readyTimeout;

  SharedPreferences? _prefs;
  Completer<void>? _ready;
  DataSource _active = DataSource.tenrai;
  bool _mutedForSession = false;
  DateTime? _mutedUntil;
  DateTime? _mutedSince;
  JikanMuteDuration _muteDuration = JikanMuteDuration.fallback;
  bool _probing = false;

  TenraiClient get tenrai => _tenrai ?? TenraiClient.instance;

  /// The server catalogue requests go to.
  DataSource get active => _active;

  /// True while a probe (launch or [testAgain]) is running.
  bool get probing => _probing;

  /// How long Tenrai stays muted after a failure.
  JikanMuteDuration get muteDuration => _muteDuration;

  /// Current clock time (injectable in tests via `now:`).
  DateTime get currentTime => _now();

  /// True when Tenrai is muted for the remainder of this app session only.
  bool get tenraiMutedForSession => _mutedForSession;

  /// The date until which Tenrai is not asked (null when not muted or muted
  /// only until the next app opening).
  DateTime? get tenraiMutedUntil =>
      !_mutedForSession && tenraiMuted ? _mutedUntil : null;

  bool get tenraiMuted {
    if (_mutedForSession) return true;
    final until = _mutedUntil;
    return until != null && _now().isBefore(until);
  }

  /// Completes once the launch choice is made (at once when [start] was never
  /// called), never after [readyTimeout]; never throws.
  Future<void> get ready {
    final ready = _ready;
    if (ready == null || ready.isCompleted) return Future<void>.value();
    return ready.future.timeout(readyTimeout, onTimeout: () {});
  }

  /// Reads the saved mute, then chooses the source of the session. Requests
  /// started meanwhile wait through [ready].
  Future<void> start(SharedPreferences prefs) async {
    _prefs = prefs;
    _mutedForSession = false;
    final ready = _ready = Completer<void>();
    try {
      _muteDuration = JikanMuteDuration.byName(prefs.getString(muteDurationKey));
      _mutedUntil = _readDate(prefs, mutedUntilKey);
      _mutedSince = _readDate(prefs, mutedSinceKey);
      if (tenraiMuted) {
        _active = DataSource.jikan;
      } else {
        await _runProbe();
      }
    } finally {
      if (!ready.isCompleted) ready.complete();
      notifyListeners();
    }
  }

  /// Asks Tenrai again now (Settings > Data sources): an answer ends the mute
  /// and makes Tenrai the source again; a verified Tenrai failure mutes it
  /// again from now (offline devices do not mute Tenrai).
  Future<DataSource> testAgain() async {
    if (_probing) return _active;
    await _runProbe();
    notifyListeners();
    return _active;
  }

  /// Changes and saves the mute duration; a running mute is recomputed from
  /// its start. The source of the session does not change.
  Future<void> setMuteDuration(JikanMuteDuration duration) async {
    _muteDuration = duration;
    if (tenraiMuted) {
      final span = duration.duration;
      if (span == null) {
        _mutedForSession = true;
        _mutedUntil = null;
      } else {
        final since = _mutedSince ?? _now();
        _mutedForSession = false;
        _mutedSince = since;
        _mutedUntil = since.add(span);
      }
    }
    notifyListeners();
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(muteDurationKey, duration.name);
    await _saveMute();
  }

  /// A Tenrai request failed at the server/5xx level, or while the device is
  /// known to have working internet. The failing request falls back to
  /// `jikan-edge` on its own; the source only switches (and Tenrai is muted)
  /// when the launch probe confirms Tenrai itself is down. One broken route
  /// (a single title answering 500) no longer mutes Tenrai for the whole app.
  /// Requests failing together share one confirmation.
  ///
  /// When [verifiedOnline] is false, the failure is ignored so losing Wi-Fi /
  /// mobile connectivity never mutes Tenrai.
  void tenraiFailed({bool verifiedOnline = true}) {
    if (!verifiedOnline) return;
    if (_active == DataSource.jikan && tenraiMuted) return;
    _confirming ??= _confirmTenraiDown().whenComplete(() => _confirming = null);
  }

  Future<void>? _confirming;

  /// Completes when the confirmation started by [tenraiFailed] is over.
  Future<void> get confirmation => _confirming ?? Future<void>.value();

  Future<void> _confirmTenraiDown() async {
    final outcome = await _askProbeOutcome();
    if (outcome == _ProbeOutcome.up) return;
    if (outcome == _ProbeOutcome.networkError) {
      final online = await _hasConnectivity() && await _isInternetReachable();
      if (!online) return;
    }
    if (_active == DataSource.jikan && tenraiMuted) return;
    _active = DataSource.jikan;
    _mute();
    notifyListeners();
  }

  /// Called when a direct Tenrai request fails with a transport/timeout error
  /// (no `jikan-edge` fallback ran alongside it). Only mutes Tenrai if the
  /// device has active connectivity and can reach the internet.
  Future<bool> reportTenraiNetworkFailure() async {
    if (_active == DataSource.jikan && tenraiMuted) return false;
    final online = await _hasConnectivity() && await _isInternetReachable();
    if (!online) return false;
    tenraiFailed(verifiedOnline: true);
    return true;
  }

  /// `jikan-edge` failed at the network level: Tenrai takes over unless it is
  /// muted. Returns true when the source changed.
  bool jikanFailed() {
    if (_active == DataSource.tenrai || tenraiMuted) return false;
    _active = DataSource.tenrai;
    notifyListeners();
    return true;
  }

  Future<void> _runProbe() async {
    _probing = true;
    notifyListeners();
    try {
      final connected = await _hasConnectivity();
      if (!connected) {
        // Offline / no Wi-Fi or mobile data: keep Tenrai active and never mute.
        if (!tenraiMuted) _active = DataSource.tenrai;
        return;
      }
      final outcome = await _askProbeOutcome();
      switch (outcome) {
        case _ProbeOutcome.up:
          _active = DataSource.tenrai;
          _mutedForSession = false;
          _mutedUntil = null;
          _mutedSince = null;
          unawaited(_saveMute());
        case _ProbeOutcome.serverError:
          _active = DataSource.jikan;
          _mute();
        case _ProbeOutcome.networkError:
          // Only mute Tenrai on a transport error if the device can actually
          // reach the internet; otherwise it's just offline/poor signal.
          final online = await _hasConnectivity() && await _isInternetReachable();
          if (online) {
            _active = DataSource.jikan;
            _mute();
          } else if (!tenraiMuted) {
            _active = DataSource.tenrai;
          }
      }
    } finally {
      _probing = false;
    }
  }

  Future<_ProbeOutcome> _askProbeOutcome() async {
    final custom = _probe;
    if (custom != null) {
      try {
        final up = await custom().timeout(probeTimeout);
        return up ? _ProbeOutcome.up : _ProbeOutcome.serverError;
      } on TimeoutException {
        return _ProbeOutcome.networkError;
      } catch (_) {
        return _ProbeOutcome.networkError;
      }
    }
    try {
      final client = _probeClient;
      final response = await (client != null ? client.get(probeUrl) : http.get(probeUrl))
          .timeout(probeTimeout);
      return response.statusCode < 500
          ? _ProbeOutcome.up
          : _ProbeOutcome.serverError;
    } on TimeoutException {
      return _ProbeOutcome.networkError;
    } catch (_) {
      return _ProbeOutcome.networkError;
    }
  }

  static bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  Future<bool> _hasConnectivity() async {
    final override = _hasConnectivityOverride;
    if (override != null) {
      try {
        return await override();
      } catch (_) {
        return false;
      }
    }
    if (_probe != null || _isFlutterTest) return true;
    try {
      final results = await Connectivity()
          .checkConnectivity()
          .timeout(const Duration(seconds: 2));
      return results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      // Plugin unavailable — treat as connected.
      return true;
    }
  }

  Future<bool> _isInternetReachable() async {
    final override = _internetReachableOverride;
    if (override != null) {
      try {
        return await override();
      } catch (_) {
        return false;
      }
    }
    // When unit tests supply a custom probe callback without an explicit
    // reachability check, preserve deterministic offline-free test behaviour.
    if (_probe != null) return true;
    if (_isFlutterTest) return false;
    try {
      final client = _probeClient;
      final response = await (client != null
              ? client.get(reachabilityProbeUrl)
              : http.get(reachabilityProbeUrl))
          .timeout(probeTimeout);
      return response.statusCode < 500;
    } catch (_) {
      return false;
    }
  }

  void _mute() {
    final now = _now();
    _mutedSince = now;
    final span = _muteDuration.duration;
    if (span == null) {
      _mutedForSession = true;
      _mutedUntil = null;
    } else {
      _mutedForSession = false;
      _mutedUntil = now.add(span);
    }
    unawaited(_saveMute());
  }

  Future<void> _saveMute() async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      final until = _mutedUntil;
      final since = _mutedSince;
      if (_mutedForSession || until == null || since == null) {
        await prefs.remove(mutedUntilKey);
        await prefs.remove(mutedSinceKey);
      } else {
        await prefs.setString(mutedUntilKey, until.toIso8601String());
        await prefs.setString(mutedSinceKey, since.toIso8601String());
      }
    } catch (e) {
      debugPrint('JikanSource: mute not saved: $e');
    }
  }

  static DateTime? _readDate(SharedPreferences prefs, String key) =>
      DateTime.tryParse(prefs.getString(key) ?? '');

  /// The server a caller building its own URL should use for [path]
  /// (`/anime/1/full`): Tenrai while it is the source and has the path, else
  /// `jikan-edge`.
  String baseFor(String path) =>
      active == DataSource.tenrai && tenraiServes(Uri.parse('$jikanBase$path'))
          ? tenraiBase
          : jikanBase;

  bool isJikan(Uri url) =>
      (url.host == jikanHost && url.path.startsWith('/v1')) ||
      (url.host == legacyJikanHost && url.path.startsWith('/v4'));

  /// Whether Tenrai has the endpoint of the Jikan URL [url].
  bool tenraiServes(Uri url) {
    if (!isJikan(url)) return false;
    final path = _jikanPath(url);
    // Server-key-only paths (`/anime/ids`…) would match `/anime/{id}`.
    if (TenraiApi.keyOnlyPaths.contains(path)) return false;
    if (!_patterns.any((p) => p.hasMatch(path))) return false;
    // Tenrai's forum endpoints only list episode / chapter threads.
    if (path.endsWith('/forum')) return url.queryParameters['filter'] == 'episode';
    return true;
  }

  /// The Tenrai URL answering the Jikan URL [url] (same path and query).
  Uri toTenrai(Uri url) {
    final base = Uri.parse(tenraiBase);
    return url.replace(
      scheme: base.scheme,
      host: base.host,
      port: base.port,
      path: '${base.path}${_jikanPath(url)}',
    );
  }

  static String _jikanPath(Uri url) {
    var path = url.path;
    if (path.startsWith('/v1')) {
      path = path.substring('/v1'.length);
    } else if (path.startsWith('/v4')) {
      path = path.substring('/v4'.length);
    }
    if (path.length > 1 && path.endsWith('/')) path = path.substring(0, path.length - 1);
    return path.isEmpty ? '/' : path;
  }

  static final List<RegExp> _patterns = [
    for (final template in TenraiApi.paths)
      RegExp('^${template.replaceAll(RegExp(r'\{[^}]+\}'), '[^/]+')}\$'),
  ];
}
