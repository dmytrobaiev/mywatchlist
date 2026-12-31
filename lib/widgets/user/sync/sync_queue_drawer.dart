import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/tracker_sync_service.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/user/sync/sync_labels.dart';
import 'package:mywatchlist/widgets/user/sync/sync_queue_cubit.dart';

/// Compact tonal status pill shown only when queued, paused, or failed list
/// writes exist. Tapping opens [SyncQueueDrawer].
class SyncQueuePill extends StatelessWidget {
  const SyncQueuePill({super.key, this.cubit});

  final SyncQueueCubit? cubit;

  @override
  Widget build(BuildContext context) {
    final resolved = cubit ?? _maybeReadCubit(context);
    if (resolved == null) return const SizedBox.shrink();

    return BlocBuilder<SyncQueueCubit, SyncQueueState>(
      bloc: resolved,
      builder: (context, state) {
        if (state.totalCount == 0) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final hasIssues = state.hasIssues;
        final bg = hasIssues ? scheme.errorContainer : scheme.surfaceContainerHigh;
        final fg = hasIssues ? scheme.onErrorContainer : scheme.onSurface;
        final label = hasIssues
            ? S.current.Asq_Pill_Issues(state.totalCount)
            : S.current.Asq_Pill_Pending(state.totalCount);

        return Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: hasIssues ? scheme.error : scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showSyncQueueDrawer(context, cubit: resolved),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.isDraining)
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                    )
                  else
                    Icon(
                      hasIssues ? Icons.sync_problem_outlined : Icons.sync,
                      size: 16,
                      color: fg,
                    ),
                  const SizedBox(width: 6),
                  Text(label, style: theme.textTheme.labelMedium?.copyWith(color: fg)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static SyncQueueCubit? _maybeReadCubit(BuildContext context) {
    try {
      return context.read<SyncQueueCubit>();
    } catch (_) {
      return null;
    }
  }
}

/// Opens the bottom drawer listing pending, paused, and failed writes.
Future<void> showSyncQueueDrawer(
  BuildContext context, {
  SyncQueueCubit? cubit,
}) {
  final resolved = cubit ?? SyncQueuePill._maybeReadCubit(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) => resolved != null
        ? BlocProvider<SyncQueueCubit>.value(
            value: resolved,
            child: const SyncQueueDrawer(),
          )
        : const SyncQueueDrawer(),
  );
}

/// Bottom sheet inspecting [EntryWriteQueueRepository] rows with Retry / Discard controls.
class SyncQueueDrawer extends StatelessWidget {
  const SyncQueueDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cubit = SyncQueuePill._maybeReadCubit(context);
    if (cubit == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(S.current.Asq_Empty, style: theme.textTheme.bodyMedium),
      );
    }

    return BlocBuilder<SyncQueueCubit, SyncQueueState>(
      bloc: cubit,
      builder: (context, state) {
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            S.current.Asq_Title,
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            state.totalCount == 0
                                ? S.current.Asq_Empty
                                : S.current.Asq_Summary(
                                    state.pendingCount,
                                    state.pausedCount,
                                    state.failedCount,
                                  ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (state.totalCount > 0)
                      TextButton.icon(
                        onPressed: state.isDraining ? null : cubit.retryAll,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(S.current.Asq_Retry_All),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (state.items.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      S.current.Asq_All_Synced,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    itemCount: state.items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) => _QueueItemCard(
                      item: state.items[index],
                      onRetry: () => cubit.retryOne(
                        state.items[index].provider,
                        state.items[index].workId,
                      ),
                      onDiscard: () => cubit.discard(
                        state.items[index].provider,
                        state.items[index].workId,
                      ),
                      onSignIn: () {
                        Navigator.of(context).pop();
                        AppRoutes.openManageAccounts(context);
                      },
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _QueueItemCard extends StatelessWidget {
  const _QueueItemCard({
    required this.item,
    required this.onRetry,
    required this.onDiscard,
    required this.onSignIn,
  });

  final PendingWrite item;
  final VoidCallback onRetry;
  final VoidCallback onDiscard;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final trackerName = TrackerSyncService.trackerName(item.provider);
    final summary = item.isDelete
        ? S.current.Asq_Action_Delete
        : entrySummary(item.patch.toSyncEntry(), isAnime: item.kind.isAnime);
    final statusText = switch (item.state) {
      PendingWriteState.pending => S.current.Asq_State_Pending,
      PendingWriteState.pausedAuth => S.current.Asq_State_Auth_Paused,
      PendingWriteState.pausedRate => S.current.Asq_State_Rate_Paused,
      PendingWriteState.failed => S.current.Asq_State_Failed,
    };
    final isError = item.state == PendingWriteState.failed ||
        item.state == PendingWriteState.pausedAuth;

    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                TrackerLogo(item.provider, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$trackerName · ${item.externalId ?? '#${item.workId}'}',
                        style: theme.textTheme.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (summary.isNotEmpty)
                        Text(
                          summary,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  statusText,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isError ? scheme.error : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (item.lastError != null && item.lastError!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.lastError == EntryWriteQueueRepository.conflictError
                    ? S.current.Asq_Changed_On_Tracker
                    : item.lastError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: isError ? scheme.error : scheme.onSurfaceVariant,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: onDiscard,
                  child: Text(S.current.Asq_Discard),
                ),
                const SizedBox(width: 4),
                if (item.state == PendingWriteState.pausedAuth)
                  FilledButton.tonal(
                    onPressed: onSignIn,
                    child: Text(S.current.Asq_Sign_In),
                  )
                else
                  FilledButton.tonal(
                    onPressed: onRetry,
                    child: Text(S.current.Asq_Retry),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
