import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/repositories/user_list_repository.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;

/// Lean MVVM ViewModel for a user's Library list backed by [UserListRepository]
/// (persistent SWR + automatic outbox overlay merge).
class LibraryListViewModel extends ChangeNotifier {
  LibraryListViewModel({
    required this.repository,
    required this.tracker,
    required this.kind,
    required this.fetcher,
    this.statusBucket = 'all',
    this.userScope,
  });

  final UserListRepository repository;
  final AccountType tracker;
  final MediaKind kind;
  final Future<List<CachedLibraryItem>> Function() fetcher;
  final String statusBucket;
  final String? userScope;

  StreamSubscription<QuerySnapshot<List<CachedLibraryItem>>>? _sub;
  List<CachedLibraryItem> _items = const <CachedLibraryItem>[];
  QuerySource? _source;
  bool _loading = false;
  Object? _error;
  bool _disposed = false;

  List<CachedLibraryItem> get items => _items;
  QuerySource? get source => _source;
  bool get loading => _loading;
  Object? get error => _error;

  void load({bool forceRefresh = false}) {
    unawaited(_sub?.cancel());
    _loading = true;
    _error = null;
    _notify();

    _sub = repository
        .watchList(
          tracker: tracker,
          kind: kind,
          fetcher: fetcher,
          statusBucket: statusBucket,
          userScope: userScope,
          forceRefresh: forceRefresh,
        )
        .listen(
          (snap) {
            _items = snap.data;
            _source = snap.source;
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
