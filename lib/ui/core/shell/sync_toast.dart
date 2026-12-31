import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_queue_cubit.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_queue_drawer.dart';

/// Non-intrusive floating pill that reacts to [EntryWriteQueueRepository.drainEvents]
/// and briefly announces completed or failed background sync drains.
class SyncToastOverlay extends StatefulWidget {
  const SyncToastOverlay({
    super.key,
    this.queue,
    this.cubit,
    this.displayDuration = const Duration(seconds: 3),
  });

  final EntryWriteQueueRepository? queue;
  final SyncQueueCubit? cubit;
  final Duration displayDuration;

  @override
  State<SyncToastOverlay> createState() => _SyncToastOverlayState();
}

class _SyncToastOverlayState extends State<SyncToastOverlay> {
  StreamSubscription<DrainEvent>? _sub;
  Timer? _hideTimer;
  DrainEvent? _active;

  EntryWriteQueueRepository? get _queue =>
      widget.queue ?? EntryWriteQueueRepository.instanceOrNull;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(covariant SyncToastOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.queue != widget.queue) {
      _detach();
      _attach();
    }
  }

  void _attach() {
    final queue = _queue;
    if (queue == null) return;
    _sub = queue.drainEvents.listen(_onEvent);
  }

  void _detach() {
    unawaited(_sub?.cancel());
    _sub = null;
  }

  void _onEvent(DrainEvent event) {
    if (!mounted || !event.hadWork) return;
    _hideTimer?.cancel();
    setState(() => _active = event);
    _hideTimer = Timer(widget.displayDuration, () {
      if (!mounted) return;
      setState(() => _active = null);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final event = _active;
    if (event == null) return const SizedBox.shrink();

    final summary = event.summary;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final bool isError = summary.failed > 0;
    final bool isPaused = !isError && summary.paused > 0;
    final Color bg = isError
        ? scheme.errorContainer
        : (isPaused ? scheme.secondaryContainer : scheme.surfaceContainerHigh);
    final Color fg = isError
        ? scheme.onErrorContainer
        : (isPaused ? scheme.onSecondaryContainer : scheme.onSurface);
    final IconData icon = isError
        ? Icons.sync_problem_rounded
        : (isPaused ? Icons.pause_circle_outline_rounded : Icons.check_circle_outline_rounded);
    final String label = isError
        ? S.current.Ash_Sync_Failed(summary.failed)
        : (isPaused
            ? S.current.Ash_Sync_Paused(summary.paused)
            : S.current.Ash_Sync_Saved(summary.succeeded));

    return Material(
      color: bg,
      elevation: 2,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isError ? scheme.error.withValues(alpha: 0.4) : scheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: (isError || isPaused)
            ? () {
                _hideTimer?.cancel();
                setState(() => _active = null);
                showSyncQueueDrawer(context, cubit: widget.cubit);
              }
            : () {
                _hideTimer?.cancel();
                setState(() => _active = null);
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
