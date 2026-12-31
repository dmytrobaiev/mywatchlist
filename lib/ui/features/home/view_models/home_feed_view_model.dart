import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/repositories/home_feed_repository.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;

/// Lean MVVM ViewModel for a Home feed section backed by [HomeFeedRepository]'s
/// tiered SWR stream (`RAM -> SQLite -> network`).
class HomeFeedSectionViewModel<T> extends ChangeNotifier {
  HomeFeedSectionViewModel({
    required this.repository,
    required this.tracker,
    required this.sectionKey,
    required this.fetcher,
    required this.encode,
    required this.decode,
    this.userScope,
  });

  final HomeFeedRepository repository;
  final AccountType tracker;
  final String sectionKey;
  final Future<T> Function() fetcher;
  final String Function(T value) encode;
  final T Function(String raw) decode;
  final String? userScope;

  StreamSubscription<QuerySnapshot<T>>? _sub;
  T? _data;
  QuerySource? _source;
  bool _loading = false;
  bool _isStale = false;
  Object? _error;
  bool _disposed = false;

  T? get data => _data;
  QuerySource? get source => _source;
  bool get loading => _loading;
  bool get isStale => _isStale;
  Object? get error => _error;
  bool get hasData => _data != null;

  void load({bool forceRefresh = false}) {
    unawaited(_sub?.cancel());
    _loading = true;
    _error = null;
    _notify();

    _sub = repository
        .watchSection<T>(
          tracker: tracker,
          sectionKey: sectionKey,
          fetcher: fetcher,
          encode: encode,
          decode: decode,
          userScope: userScope,
          forceRefresh: forceRefresh,
        )
        .listen(
          (snap) {
            _data = snap.data;
            _source = snap.source;
            _isStale = snap.isStale;
            _loading = snap.isStale;
            _error = null;
            _notify();
          },
          onError: (Object err) {
            _error = err;
            _loading = false;
            _notify();
          },
          onDone: () {
            if (_loading) {
              _loading = false;
              _notify();
            }
          },
        );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
