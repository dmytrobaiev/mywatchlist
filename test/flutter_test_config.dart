import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/services/cache/session_memo.dart';

import 'helpers/no_network.dart';

/// Applies to every test under `test/` (smoke and `test/units/**`):
/// any real network access fails with [NetworkAccessInTest], and each test starts with
/// nothing kept by the session caches (a title read by one test is not another's answer).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  forbidNetwork();
  setUp(() {
    SessionMemo.clearAll();
    QueryCache.instance.evictMemory();
  });
  await testMain();
}
