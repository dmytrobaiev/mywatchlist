import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_data.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_states.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart' show openSimklTitle;
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The day an activity of [at] falls on, as the History tab heads it: "Today", "Yesterday",
/// then the date.
String simklHistoryDay(DateTime at, {DateTime? now, DateFormat? format}) {
  final local = at.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  final day = DateTime(local.year, local.month, local.day);
  final diff = DateTime(today.year, today.month, today.day).difference(day).inDays;
  if (diff == 0) return S.current.Prof_Today;
  if (diff == 1) return S.current.Prof_Yesterday;
  return (format ?? DateFormat.yMMMEd()).format(day);
}

/// The History tab (MAL's): the latest list activity of every catalogue, by day, with an
/// All / TV shows / Anime / Movies filter. Read from the lists (`last_watched_at`, the rating
/// date), so it asks Simkl nothing more.
class SimklHistorySection extends StatefulWidget {
  final SimklProfileData data;
  final String storageKey;

  const SimklHistorySection({super.key, required this.data, required this.storageKey});

  @override
  State<SimklHistorySection> createState() => _SimklHistorySectionState();
}

class _SimklHistorySectionState extends State<SimklHistorySection> with AutomaticKeepAliveClientMixin {
  SimklKind? _kind;

  /// The rows of the last build and what they were made from (a keep-alive or a theme rebuild
  /// does not walk the history again).
  List<Widget>? _rows;
  (SimklProfileData, SimklKind?, String)? _rowsOf;

  @override
  bool get wantKeepAlive => true;

  List<Widget> _buildRows(List<ListEntryView> all) {
    final key = (widget.data, _kind, Intl.getCurrentLocale());
    final kept = _rows;
    if (kept != null && _rowsOf == key) return kept;
    final format = DateFormat.yMMMEd();
    final now = DateTime.now();
    final shown = [for (final e in all) if (_kind == null || SimklKind.ofCategory(e.category) == _kind) e];
    final days = [for (final e in shown) simklHistoryDay(e.updatedAt!, now: now, format: format)];
    final rows = <Widget>[];
    for (var i = 0; i < shown.length; i++) {
      final d = days[i];
      if (i == 0 || days[i - 1] != d) {
        var count = 1;
        while (i + count < shown.length && days[i + count] == d) {
          count++;
        }
        rows.add(_DayHeader(title: d, count: count));
      }
      rows.add(_HistoryTile(entry: shown[i]));
    }
    _rowsOf = key;
    return _rows = rows;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = S.of(context);
    final all = widget.data.history;
    if (all.isEmpty) {
      return SimklProfileTabScroll(
        storageKey: widget.storageKey,
        slivers: [simklTabFill(SimklProfileMessage(icon: Icons.history, title: s.Prof_History_Empty))],
      );
    }
    final kinds = {for (final e in all) SimklKind.ofCategory(e.category)};
    final rows = _buildRows(all);
    return SimklProfileTabScroll(
      storageKey: widget.storageKey,
      slivers: [
        if (kinds.length > 1)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(s.Prof_History_All),
                    selected: _kind == null,
                    onSelected: (_) => setState(() => _kind = null),
                  ),
                  for (final k in SimklKind.values)
                    if (kinds.contains(k))
                      ChoiceChip(
                        label: Text(simklKindLabel(k)),
                        selected: _kind == k,
                        onSelected: (_) => setState(() => _kind = k),
                      ),
                ],
              ),
            ),
          ),
        SliverList.builder(itemCount: rows.length, itemBuilder: (context, i) => rows[i]),
      ],
    );
  }
}

class _DayHeader extends StatelessWidget {
  final String title;
  final int count;

  const _DayHeader({required this.title, required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Row(
        children: [
          Expanded(child: Semantics(header: true, child: Text(title, style: theme.textTheme.titleSmall))),
          Text(
            S.of(context).Prof_History_Items(count),
            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  final ListEntryView entry;

  const _HistoryTile({required this.entry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = entry;
    final status = e.status;
    final subtitle = [
      if (status != null) status.label(isAnime: true),
      if (e.category != 'movie') e.total > 0 ? '${e.progress} / ${e.total}' : '${e.progress}',
      if (e.score > 0) '★ ${e.score}',
    ].join(' · ');
    return ListTile(
      leading: AppImage(
        url: e.imageUrl,
        width: 40,
        height: 56,
        borderRadius: BorderRadius.circular(6),
        placeholderColor: theme.colorScheme.surfaceContainerHighest,
      ),
      title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: Text(DateFormat.Hm().format(e.updatedAt!.toLocal()), style: theme.textTheme.labelSmall),
      onTap: () => openSimklTitle(
        context,
        simklId: e.id,
        kind: SimklKind.ofCategory(e.category),
        title: e.title,
        posterUrl: e.imageUrl,
      ),
    );
  }
}
