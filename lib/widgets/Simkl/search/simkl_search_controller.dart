import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_title_language.dart';
import 'package:mywatchlist/widgets/Simkl/search/simkl_search_history.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Anime kind / format filter supported by Simkl search.
///
/// Simkl in MyWatchList tracks anime (no manga); results returned by
/// `GET /search/anime` can be filtered by Simkl's anime formats.
enum SimklSearchKind {
  all(SimklFormat.all),
  tv(SimklFormat.tv),
  movies(SimklFormat.movies),
  ova(SimklFormat.ovas),
  ona(SimklFormat.onas);

  const SimklSearchKind(this.format);

  /// Corresponding [SimklFormat] for Simkl catalogue calls.
  final SimklFormat format;

  /// Localized chip label.
  String label(S s) => switch (this) {
        SimklSearchKind.all => s.Sks_Kind_All,
        SimklSearchKind.tv => s.Sks_Kind_Tv,
        SimklSearchKind.movies => s.Sks_Kind_Movies,
        SimklSearchKind.ova => s.Sks_Kind_Ova,
        SimklSearchKind.ona => s.Sks_Kind_Ona,
      };

  /// Whether [media] matches this kind filter.
  bool matches(SimklMedia media) {
    if (this == SimklSearchKind.all) return true;
    final raw = media.animeType?.trim().toLowerCase();
    if (raw == null || raw.isEmpty) return false;
    return switch (this) {
      SimklSearchKind.all => true,
      SimklSearchKind.tv => raw == 'tv' || raw == 'series' || raw == 'tv series',
      SimklSearchKind.movies => raw == 'movie' || raw == 'movies' || raw == 'film',
      SimklSearchKind.ova => raw == 'ova' || raw == 'ovas',
      SimklSearchKind.ona => raw == 'ona' || raw == 'onas',
    };
  }
}

/// Lifecycle phase of a Simkl search request.
enum SimklSearchPhase { idle, loading, ready, failed }

/// Shared search state, debouncing, kind filtering, and history recording for
/// both [SimklExplorePage] (inline search) and [SimklSearchScreen] (standalone).
class SimklSearchController extends ChangeNotifier {
  SimklSearchController({
    SimklDiscoverService? service,
    SimklSearchHistory? history,
    SimklSearchKind initialKind = SimklSearchKind.all,
    this.debounceDuration = const Duration(milliseconds: 400),
    this.limit = 30,
  })  : _serviceOverride = service,
        _historyOverride = history,
        _kind = initialKind;

  final SimklDiscoverService? _serviceOverride;
  final SimklSearchHistory? _historyOverride;

  /// Delay before firing a search after the user stops typing.
  final Duration debounceDuration;

  /// Maximum results requested per search call.
  final int limit;

  Timer? _debounce;
  int _token = 0;
  bool _disposed = false;

  String _query = '';
  SimklSearchKind _kind;
  bool _hideInMyList = false;
  SimklSearchPhase _phase = SimklSearchPhase.idle;
  List<SimklMedia> _rawResults = const [];
  List<SimklMedia>? _cachedResults;
  Map<int, ListEntryView> _listById = const {};
  Object? _lastError;

  SimklDiscoverService get service => _serviceOverride ?? SimklDiscoverService.instance;
  SimklSearchHistory get history => _historyOverride ?? SimklSearchHistory.instance;

  /// Active trimmed query; empty when idle.
  String get query => _query;

  /// Currently selected kind filter.
  SimklSearchKind get kind => _kind;

  /// Whether titles already in the user's Simkl list are hidden.
  bool get hideInMyList => _hideInMyList;

  /// Current loading / result / error phase.
  SimklSearchPhase get phase => _phase;

  /// True once a non-empty search has been started.
  bool get isActive => _query.isNotEmpty;

  /// True when any client-side filter narrows [rawResults].
  bool get hasFilters => _kind != SimklSearchKind.all || _hideInMyList;

  /// Unfiltered results returned by Simkl for [query].
  List<SimklMedia> get rawResults => _rawResults;

  /// User's Simkl list entries keyed by `simklId`, used for badges and filtering.
  Map<int, ListEntryView> get listById => _listById;

  /// Last error thrown while searching, cleared on the next request.
  Object? get lastError => _lastError;

  /// Results after applying [kind] and [hideInMyList].
  List<SimklMedia> get results => _cachedResults ??= _computeResults();

  List<SimklMedia> _computeResults() {
    if (_rawResults.isEmpty) return const [];
    if (_kind == SimklSearchKind.all && (!_hideInMyList || _listById.isEmpty)) {
      return _rawResults;
    }
    return [
      for (final item in _rawResults)
        if (_kind.matches(item) && (!_hideInMyList || !_listById.containsKey(item.simklId))) item,
    ];
  }

  /// Handles live text edits with debouncing; clearing the text resets to [SimklSearchPhase.idle].
  void onQueryChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      clear();
      return;
    }
    _debounce = Timer(debounceDuration, () {
      if (!_disposed) unawaited(search(trimmed));
    });
  }

  /// Submits [value] immediately (cancelling any pending debounce) and saves it to recent history.
  Future<void> submit(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      clear();
      return Future<void>.value();
    }
    return search(trimmed, recordHistory: true);
  }

  /// Executes a search for [text]. Stale responses are discarded automatically.
  Future<void> search(String text, {bool recordHistory = false}) async {
    _debounce?.cancel();
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      clear();
      return;
    }
    if (recordHistory) unawaited(history.add(trimmed));
    final token = ++_token;
    _query = trimmed;
    _phase = SimklSearchPhase.loading;
    _lastError = null;
    _notify();
    try {
      final items = await service.search(trimmed, limit: limit);
      if (_disposed || token != _token) return;
      final lang = SimklTitlePreference.language;
      _rawResults = [for (final item in items) item.retitled(lang)];
      _cachedResults = null;
      _phase = SimklSearchPhase.ready;
      _notify();
    } catch (error) {
      if (_disposed || token != _token) return;
      _lastError = error;
      _phase = SimklSearchPhase.failed;
      _notify();
    }
  }

  /// Persists the current active query in Simkl's recent history (e.g. when a result is tapped).
  void recordCurrentQuery() {
    if (_query.isNotEmpty) unawaited(history.add(_query));
  }

  /// Updates the active kind filter without issuing an extra network call.
  void setKind(SimklSearchKind next) {
    if (_kind == next) return;
    _kind = next;
    _cachedResults = null;
    _notify();
  }

  /// Toggles hiding titles already present in [listById].
  void setHideInMyList(bool value) {
    if (_hideInMyList == value) return;
    _hideInMyList = value;
    _cachedResults = null;
    _notify();
  }

  /// Resets [kind] and [hideInMyList] back to their defaults.
  void resetFilters() {
    if (!hasFilters) return;
    _kind = SimklSearchKind.all;
    _hideInMyList = false;
    _cachedResults = null;
    _notify();
  }

  /// Provides the user's Simkl list keyed by `simklId`.
  void setListById(Map<int, ListEntryView> list) {
    _listById = list;
    _cachedResults = null;
    _notify();
  }

  /// Re-runs the current [query] when active.
  Future<void> retry() {
    if (_query.isEmpty) return Future<void>.value();
    return search(_query);
  }

  /// Cancels any pending or in-flight search and returns to [SimklSearchPhase.idle].
  void clear() {
    _debounce?.cancel();
    _token++;
    if (_query.isEmpty && _rawResults.isEmpty && _phase == SimklSearchPhase.idle) {
      return;
    }
    _query = '';
    _rawResults = const [];
    _cachedResults = null;
    _lastError = null;
    _phase = SimklSearchPhase.idle;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _disposed = true;
    super.dispose();
  }
}
