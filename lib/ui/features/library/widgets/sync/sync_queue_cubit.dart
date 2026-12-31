import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';

/// UI state of the offline write outbox & secondary fan-out queue.
class SyncQueueState extends Equatable {
  final List<PendingWrite> items;
  final bool isDraining;

  const SyncQueueState({
    this.items = const <PendingWrite>[],
    this.isDraining = false,
  });

  int get totalCount => items.length;

  int get pendingCount =>
      items.where((i) => i.state == PendingWriteState.pending).length;

  int get pausedCount => items
      .where((i) =>
          i.state == PendingWriteState.pausedAuth ||
          i.state == PendingWriteState.pausedRate)
      .length;

  int get failedCount =>
      items.where((i) => i.state == PendingWriteState.failed).length;

  bool get hasIssues => pausedCount > 0 || failedCount > 0;

  @override
  List<Object?> get props => <Object?>[items, isDraining];
}

/// Cubit exposing [EntryWriteQueueRepository] state reactively to the UI.
class SyncQueueCubit extends Cubit<SyncQueueState> {
  SyncQueueCubit({required EntryWriteQueueRepository repository})
      : _repository = repository,
        super(const SyncQueueState()) {
    _sub = _repository.changes.listen((_) => unawaited(refresh()));
    unawaited(refresh());
  }

  final EntryWriteQueueRepository _repository;
  StreamSubscription<void>? _sub;

  Future<void> refresh() async {
    try {
      final items = await _repository.listAll();
      if (!isClosed) {
        emit(SyncQueueState(items: items, isDraining: _repository.isDraining));
      }
    } catch (_) {
      // Ignore reads against a closed DB during shutdown/test teardown.
    }
  }

  Future<void> retryAll() async {
    await _repository.retryAll();
    await _repository.drainAll();
  }

  Future<void> retryOne(AccountType provider, int workId) async {
    await _repository.retryOne(provider, workId);
    await _repository.drainProvider(provider);
  }

  Future<void> discard(AccountType provider, int workId) async {
    await _repository.discard(provider, workId);
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
