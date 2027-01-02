import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_stats_service.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart' show SimklFormat;
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_data.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_states.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart' show openSimklMedia;
import 'package:mywatchlist/widgets/common/app_image.dart';

/// The Lists tab: the custom lists of a PRO or VIP account (`/lists/user/{id}`); a tap shows
/// the titles of the list (`/lists/{id}`), kept for the session.
class SimklListsSection extends StatelessWidget {
  final SimklProfileData data;
  final String storageKey;
  final SimklStatsService? service;
  final SimklProfileMemo? memo;

  const SimklListsSection({super.key, required this.data, required this.storageKey, this.service, this.memo});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final lists = data.lists;
    if (lists.isEmpty) {
      return SimklProfileTabScroll(
        storageKey: storageKey,
        slivers: [
          simklTabFill(SimklProfileMessage(
            icon: Icons.collections_bookmark_outlined,
            title: data.account != null && !data.isPaid ? s.Skpf_Lists_Paid_Only : s.Skpf_Lists_Empty,
          )),
        ],
      );
    }
    return SimklProfileTabScroll(
      storageKey: storageKey,
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
        SliverList.builder(
          itemCount: lists.length,
          itemBuilder: (context, i) => _ListTile(list: lists[i], service: service, memo: memo),
        ),
      ],
    );
  }
}

class _ListTile extends StatelessWidget {
  final SimklCustomList list;
  final SimklStatsService? service;
  final SimklProfileMemo? memo;

  const _ListTile({required this.list, this.service, this.memo});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.secondaryContainer,
        foregroundColor: theme.colorScheme.onSecondaryContainer,
        child: const Icon(Icons.list_alt_rounded),
      ),
      title: Text(list.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: list.count > 0
          ? Text(SimklFormat.count(list.count), style: theme.textTheme.labelLarge)
          : const Icon(Icons.chevron_right_rounded),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => SimklListItemsSheet(list: list, service: service, memo: memo),
      ),
    );
  }
}

/// The titles of one custom list.
class SimklListItemsSheet extends StatefulWidget {
  final SimklCustomList list;
  final SimklStatsService? service;
  final SimklProfileMemo? memo;

  const SimklListItemsSheet({super.key, required this.list, this.service, this.memo});

  @override
  State<SimklListItemsSheet> createState() => _SimklListItemsSheetState();
}

class _SimklListItemsSheetState extends State<SimklListItemsSheet> {
  late Future<List<SimklMedia>> _future = _load();

  Future<List<SimklMedia>> _load() async {
    final memo = widget.memo ?? SimklProfileMemo.instance;
    final kept = memo.listItems(widget.list.id);
    if (kept != null) return kept;
    final items = await (widget.service ?? SimklStatsService.instance).listItems(widget.list.id);
    memo.putListItems(widget.list.id, items);
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = S.of(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(widget.list.name, style: theme.textTheme.titleLarge),
          ),
          Expanded(
            child: FutureBuilder<List<SimklMedia>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) return const SimklProfileLoading();
                if (snapshot.hasError) {
                  return SimklProfileMessage(
                    icon: Icons.cloud_off_outlined,
                    title: s.Prof_Error_Body,
                    actionLabel: s.Prof_Retry,
                    onAction: () => setState(() => _future = _load()),
                  );
                }
                final items = snapshot.data ?? const <SimklMedia>[];
                if (items.isEmpty) return SimklProfileMessage(icon: Icons.inbox_outlined, title: s.Skpf_Lists_Empty_List);
                return ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) => ListTile(
                    leading: AppImage(
                      url: items[i].posterUrl,
                      width: 40,
                      height: 56,
                      borderRadius: BorderRadius.circular(6),
                      placeholderColor: theme.colorScheme.surfaceContainerHighest,
                    ),
                    title: Text(items[i].title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () => openSimklMedia(context, items[i]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
