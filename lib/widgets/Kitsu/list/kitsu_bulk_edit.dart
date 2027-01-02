import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuRatingSystem;
import 'package:mywatchlist/widgets/Kitsu/list/kitsu_edit_fields.dart';
import 'package:mywatchlist/widgets/user/edit/edit_fields.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

// The bulk edit of the Kitsu list: the sheet (status, rating and private of the picked
// titles), and the progress dialog that names the titles that failed. Drawn like MyAnimeList's
// and AniList's bulk edit, with Kitsu's statuses, words and rating system.

/// What the bulk sheet changes on every picked title: [status] null keeps each one's status,
/// [rating] null keeps each rating and 0 takes it off, [private] null keeps each setting.
class KitsuBulkInput {
  final ListEntryStatus? status;
  final int? rating;
  final bool? private;

  const KitsuBulkInput({this.status, this.rating, this.private});

  bool get isEmpty => status == null && rating == null && private == null;

  /// The attributes of the one-per-title PATCH (everything but the status, which Kitsu changes
  /// for every title at once).
  Map<String, Object?> get perTitle => {
        if (rating != null) 'ratingTwenty': rating! > 0 ? rating : null,
        if (private != null) 'private': private,
      };
}

/// The bulk sheet for [count] titles. Null when cancelled.
Future<KitsuBulkInput?> showKitsuBulkSheet(
  BuildContext context,
  int count,
  bool isAnime,
  KitsuRatingSystem system,
) =>
    showModalBottomSheet<KitsuBulkInput>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => KitsuBulkSheet(count: count, isAnime: isAnime, system: system),
    );

class KitsuBulkSheet extends StatefulWidget {
  final int count;
  final bool isAnime;
  final KitsuRatingSystem system;

  const KitsuBulkSheet({super.key, required this.count, required this.isAnime, required this.system});

  @override
  State<KitsuBulkSheet> createState() => _KitsuBulkSheetState();
}

class _KitsuBulkSheetState extends State<KitsuBulkSheet> {
  ListEntryStatus? _status;
  int? _rating;
  bool? _private;

  KitsuBulkInput get _input => KitsuBulkInput(status: _status, rating: _rating, private: _private);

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
                key: const ValueKey('kitsu-bulk-cancel'),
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
                key: const ValueKey('kitsu-bulk-save'),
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
          FieldCaption(
            S.current.Status,
            action: _status == null
                ? Text(S.current.Alf_Unchanged,
                    style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant))
                : KitsuStatusBadge(status: _status!, isAnime: widget.isAnime),
          ),
          const SizedBox(height: 6),
          KitsuStatusRow(
            key: const ValueKey('kitsu-bulk-status'),
            status: _status,
            isAnime: widget.isAnime,
            onChanged: (s) => setState(() => _status = s),
            onCleared: () => setState(() => _status = null),
          ),
          const SizedBox(height: 12),
          KitsuSwitchRow(
            key: const ValueKey('kitsu-bulk-change-rating'),
            label: S.current.Kli_Change_Rating,
            icon: Icons.star_outline_rounded,
            value: _rating != null,
            onChanged: (on) => setState(() => _rating = on ? 0 : null),
          ),
          if (_rating != null) ...[
            KitsuRatingField(
              key: const ValueKey('kitsu-bulk-rating'),
              system: widget.system,
              twenty: _rating!,
              onChanged: (v) => setState(() => _rating = v),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 4),
          FieldCaption(S.current.Kr_Private),
          ExpressiveSegmentedRow<int>(
            key: const ValueKey('kitsu-bulk-private'),
            height: 40,
            options: [
              (value: 0, label: S.current.Alf_Unchanged),
              (value: 1, label: S.current.Alf_Yes),
              (value: 2, label: S.current.Alf_No),
            ],
            selected: _private == null ? 0 : (_private! ? 1 : 2),
            onSelected: (v) => setState(() => _private = switch (v) {
                  1 => true,
                  2 => false,
                  _ => null,
                }),
          ),
        ],
      ),
    );
  }
}

/// What a Kitsu bulk write did: how many titles went through, which did not, and whether the
/// session ended.
class KitsuBulkOutcome {
  final int done;
  final List<ListEntryView> failed;
  final bool sessionExpired;

  const KitsuBulkOutcome(this.done, this.failed, {this.sessionExpired = false});
}

/// The titles of a failure line: the first three, then "and N more".
String kitsuFailedTitles(List<ListEntryView> failed) {
  const shown = 3;
  final names = [for (final e in failed.take(shown)) e.title].join(', ');
  return failed.length > shown ? '$names, ${S.current.Bulk_And_More(failed.length - shown)}' : names;
}

/// Runs [work] behind a dialog that shows how many of [total] titles are done, then a message
/// with the result naming the titles that failed. Answers the outcome.
Future<KitsuBulkOutcome> runKitsuBulk(
  BuildContext context, {
  required int total,
  required Future<KitsuBulkOutcome> Function(void Function(int done) onProgress) work,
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
              Text(S.of(context).Kli_Progress(done, total)),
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
  final KitsuBulkOutcome result;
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
      ? s.Kitsu_Session_Expired
      : failed.isEmpty
          ? s.Bulk_Done(result.done)
          : '${s.Bulk_Partial(result.done, failed.length)}\n${s.Skb_Failed_Titles(kitsuFailedTitles(failed))}';
  if (messenger != null && messenger.mounted) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
  return result;
}
