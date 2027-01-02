import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/Simkl/edit/simkl_edit_fields.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

// The bulk edit of the Simkl list: the sheet (status and score of the picked titles), the
// confirmation before a removal and the progress dialog. Drawn like MyAnimeList's and AniList's
// bulk edit, with Simkl's statuses and words.

/// What the bulk sheet changes on every picked title: [status] null keeps each one's status,
/// [score] null keeps each score and 0 takes it off.
class SimklBulkInput {
  final ListEntryStatus? status;
  final int? score;

  const SimklBulkInput({this.status, this.score});

  bool get isEmpty => status == null && score == null;
}

/// The bulk sheet for [count] titles offering [statuses] (a movie list has three). Null when
/// cancelled.
Future<SimklBulkInput?> showSimklBulkSheet(
  BuildContext context,
  int count,
  Set<ListEntryStatus> statuses,
) =>
    showModalBottomSheet<SimklBulkInput>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => SimklBulkSheet(count: count, statuses: statuses),
    );

class SimklBulkSheet extends StatefulWidget {
  final int count;
  final Set<ListEntryStatus> statuses;

  const SimklBulkSheet({super.key, required this.count, required this.statuses});

  @override
  State<SimklBulkSheet> createState() => _SimklBulkSheetState();
}

class _SimklBulkSheetState extends State<SimklBulkSheet> {
  ListEntryStatus? _status;
  int? _score;

  SimklBulkInput get _input => SimklBulkInput(status: _status, score: _score);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final saveBg = isDark ? Colors.white : scheme.primary;
    final saveFg = isDark ? Colors.black : scheme.onPrimary;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              TextButton(
                key: const ValueKey('simkl-bulk-cancel'),
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(foregroundColor: scheme.onSurface),
                child: Text(S.current.Cancel),
              ),
              Expanded(
                child: Text(
                  S.current.Alf_Edit_Selected(widget.count),
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              FilledButton(
                key: const ValueKey('simkl-bulk-save'),
                onPressed: _input.isEmpty ? null : () => Navigator.of(context).pop(_input),
                style: FilledButton.styleFrom(
                  backgroundColor: saveBg,
                  foregroundColor: saveFg,
                  shape: const StadiumBorder(),
                  minimumSize: const Size(76, 40),
                ),
                child: Text(S.current.Edit_Save, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SimklFieldCaption(
            S.current.Status,
            action: _status == null
                ? Text(S.current.Alf_Unchanged,
                    style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant))
                : SimklStatusBadge(status: _status!),
          ),
          const SizedBox(height: 6),
          SimklStatusRow(
            key: const ValueKey('simkl-bulk-status'),
            status: _status,
            statuses: widget.statuses,
            onChanged: (s) => setState(() => _status = s),
            onCleared: () => setState(() => _status = null),
          ),
          const SizedBox(height: 12),
          SimklSwitchRow(
            key: const ValueKey('simkl-bulk-change-score'),
            label: S.current.Alf_Change_Score,
            icon: Icons.star_outline_rounded,
            value: _score != null,
            onChanged: (on) => setState(() => _score = on ? 0 : null),
          ),
          if (_score != null) ...[
            const SizedBox(height: 4),
            SimklScoreBar(
              key: const ValueKey('simkl-bulk-score'),
              score: _score!,
              onChanged: (v) => setState(() => _score = v.clamp(0, 10)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Asks before removing [count] titles from the Simkl list.
Future<bool> confirmSimklBulkRemove(BuildContext context, int count) async {
  final s = S.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(s.Bulk_Remove_Confirm(count)),
      content: Text(s.Skb_Remove_Desc),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.Cancel)),
        FilledButton.tonal(
          key: const ValueKey('simkl-bulk-remove-confirm'),
          onPressed: () => Navigator.pop(context, true),
          child: Text(s.Bulk_Remove),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// What a Simkl bulk write did: how many titles went through, which did not, and whether the
/// session ended.
class SimklBulkOutcome {
  final int done;
  final List<ListEntryView> failed;
  final bool sessionExpired;

  const SimklBulkOutcome(this.done, this.failed, {this.sessionExpired = false});
}

/// The titles of a failure line: the first three, then "and N more".
String simklFailedTitles(List<ListEntryView> failed) {
  const shown = 3;
  final names = [for (final e in failed.take(shown)) e.title].join(', ');
  return failed.length > shown ? '$names, ${S.current.Bulk_And_More(failed.length - shown)}' : names;
}

/// Runs [work] behind a dialog that shows how many of [total] titles are done, then a message
/// with the result naming the titles that failed. Answers the outcome.
Future<SimklBulkOutcome> runSimklBulk(
  BuildContext context, {
  required int total,
  required Future<SimklBulkOutcome> Function(void Function(int done) onProgress) work,
}) async {
  final progress = ValueNotifier<int>(0);
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.maybeOf(context);
  var dialogOpen = true;
  var disposed = false;
  final dialogFuture = showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: ValueListenableBuilder<int>(
          valueListenable: progress,
          builder: (context, done, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(S.of(context).Skb_Progress(done, total)),
              const SizedBox(height: 16),
              LinearProgressIndicator(value: total == 0 ? null : done / total),
            ],
          ),
        ),
      ),
    ),
  );
  unawaited(dialogFuture.whenComplete(() {
    dialogOpen = false;
    disposed = true;
    progress.dispose();
  }));
  final SimklBulkOutcome result;
  try {
    result = await work((done) {
      if (!disposed) progress.value = done;
    });
  } finally {
    if (dialogOpen && navigator.mounted) navigator.pop();
  }
  final s = S.current;
  final failed = result.failed;
  final message = result.sessionExpired
      ? s.Sk_Session_Expired
      : failed.isEmpty
          ? s.Bulk_Done(result.done)
          : '${s.Bulk_Partial(result.done, failed.length)}\n${s.Skb_Failed_Titles(simklFailedTitles(failed))}';
  if (messenger != null && messenger.mounted) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
  return result;
}
