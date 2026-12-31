import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/repositories/media_detail_repository.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/models/media_detail_snapshot.dart';

/// Lean MVVM ViewModel for a media detail screen backed by
/// [MediaDetailRepository.watchComposed] (Catalogue-style multi-source
/// composition + tiered SWR).
class MediaDetailViewModel extends ChangeNotifier {
  MediaDetailViewModel({
    required this.repository,
    required this.primaryTracker,
    required this.kind,
    required this.primarySiteId,
    required this.primaryFetcher,
    this.secondaryFetchers =
        const <AccountType, Future<MediaDetailSnapshot?> Function(String)>{},
  });

  final MediaDetailRepository repository;
  final AccountType primaryTracker;
  final MediaKind kind;
  final String primarySiteId;
  final Future<MediaDetailSnapshot> Function() primaryFetcher;
  final Map<AccountType, Future<MediaDetailSnapshot?> Function(String siteId)>
      secondaryFetchers;

  StreamSubscription<QuerySnapshot<MediaDetailSnapshot>>? _sub;
  MediaDetailSnapshot? _detail;
  QuerySource? _source;
  bool _loading = false;
  Object? _error;
  bool _disposed = false;

  MediaDetailSnapshot? get detail => _detail;
  QuerySource? get source => _source;
  bool get loading => _loading;
  Object? get error => _error;

  void load({bool forceRefresh = false}) {
    unawaited(_sub?.cancel());
    _loading = true;
    _error = null;
    _notify();

    _sub = repository
        .watchComposed(
          primaryTracker: primaryTracker,
          kind: kind,
          primarySiteId: primarySiteId,
          primaryFetcher: primaryFetcher,
          secondaryFetchers: secondaryFetchers,
          forceRefresh: forceRefresh,
        )
        .listen(
          (snap) {
            _detail = snap.data;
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
