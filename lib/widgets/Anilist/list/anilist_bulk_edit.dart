import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_user_list_adapter.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_edit_fields.dart';
import 'package:mywatchlist/widgets/user/edit/edit_fields.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Sends [input] for every entry of [entries] in one request and applies the answer to the
/// rows and the kept list; answers the saved rows.
Future<List<ListEntryView>> applyAnilistBulkEdit(
  AnilistUserListAdapter adapter, {
  required String category,
  required List<ListEntryView> entries,
  required AnilistBulkInput input,
}) async {
  final byEntryId = <int, ListEntryView>{};
  for (final e in entries) {
    final d = adapter.lists.detailOf(category, e.id);
    if (d != null && d.entryId > 0) byEntryId[d.entryId] = e;
  }
  final saved = await adapter.writer.updateMany(byEntryId.keys.toList(), input);
  final out = <ListEntryView>[];
  for (final json in saved) {
    final entryId = (json['id'] as num?)?.toInt();
    final view = byEntryId[entryId];
    if (view == null) continue;
    final detail = adapter.lists.detailOf(category, view.id);
    if (detail == null) continue;
    out.add(adapter.applyDetail(view, detail.merge(json)));
  }
  return out;
}

/// The fields a selection of [count] entries can change at once (`UpdateMediaListEntries`:
/// status, score, priority, private, hidden), each unchanged until touched. Answers them, null
/// when cancelled.
Future<AnilistBulkInput?> showAnilistBulkSheet(
  BuildContext context,
  int count,
  bool isAnime,
  AnilistListOptions options,
) =>
    showModalBottomSheet<AnilistBulkInput>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => AnilistBulkSheet(count: count, isAnime: isAnime, options: options),
    );

class AnilistBulkSheet extends StatefulWidget {
  final int count;
  final bool isAnime;
  final AnilistListOptions options;

  const AnilistBulkSheet({super.key, required this.count, required this.isAnime, required this.options});

  @override
  State<AnilistBulkSheet> createState() => _AnilistBulkSheetState();
}

class _AnilistBulkSheetState extends State<AnilistBulkSheet> {
  String? _status;
  int? _scoreRaw;
  int? _priority;
  bool? _private;
  bool? _hidden;

  AnilistBulkInput get _input => AnilistBulkInput(
        status: _status,
        scoreRaw: _scoreRaw,
        priority: _priority,
        private: _private,
        hiddenFromStatusLists: _hidden,
      );

  /// Unchanged / Yes / No.
  Widget _tri(Key key, String label, bool? value, ValueChanged<bool?> onChanged) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldCaption(label),
          ExpressiveSegmentedRow<int>(
            key: key,
            height: 40,
            options: [
              (value: 0, label: S.current.Alf_Unchanged),
              (value: 1, label: S.current.Alf_Yes),
              (value: 2, label: S.current.Alf_No),
            ],
            selected: value == null ? 0 : (value ? 1 : 2),
            onSelected: (v) => onChanged(switch (v) {
              1 => true,
              2 => false,
              _ => null,
            }),
          ),
          const SizedBox(height: 12),
        ],
      );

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
                key: const ValueKey('al-bulk-save'),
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
                : AnilistStatusBadge(status: _status!, isAnime: widget.isAnime),
          ),
          const SizedBox(height: 6),
          AnilistStatusRow(
            key: const ValueKey('al-bulk-status'),
            status: _status,
            isAnime: widget.isAnime,
            onChanged: (s) => setState(() => _status = s),
            onCleared: () => setState(() => _status = null),
          ),
          const SizedBox(height: 12),
          AnilistSwitchRow(
            key: const ValueKey('al-bulk-change-score'),
            label: S.current.Alf_Change_Score,
            icon: Icons.star_outline_rounded,
            value: _scoreRaw != null,
            onChanged: (on) => setState(() => _scoreRaw = on ? 0 : null),
          ),
          if (_scoreRaw != null) ...[
            AnilistScoreField(
              format: widget.options.scoreFormat,
              raw: _scoreRaw!,
              onChanged: (v) => setState(() => _scoreRaw = v),
            ),
            const SizedBox(height: 8),
          ],
          AnilistSwitchRow(
            key: const ValueKey('al-bulk-change-priority'),
            label: S.current.Alf_Change_Priority,
            icon: Icons.flag_outlined,
            value: _priority != null,
            onChanged: (on) => setState(() => _priority = on ? 0 : null),
          ),
          if (_priority != null) ...[
            const SizedBox(height: 4),
            ExpressiveSegmentedRow<int>(
              key: const ValueKey('al-bulk-priority'),
              height: 40,
              options: [for (var i = 0; i <= 5; i++) (value: i, label: i == 0 ? '–' : '$i')],
              selected: _priority!,
              onSelected: (v) => setState(() => _priority = v),
            ),
          ],
          const SizedBox(height: 12),
          _tri(const ValueKey('al-bulk-private'), S.current.Alf_Private, _private,
              (v) => setState(() => _private = v)),
          if (widget.options.customLists.isNotEmpty)
            _tri(const ValueKey('al-bulk-hidden'), S.current.Alf_Hidden, _hidden,
                (v) => setState(() => _hidden = v)),
        ],
      ),
    );
  }
}
