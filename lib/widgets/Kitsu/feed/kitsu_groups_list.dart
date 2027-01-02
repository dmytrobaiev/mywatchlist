import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_parts.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// A group's square picture, a groups icon without one.
class KitsuGroupAvatar extends StatelessWidget {
  const KitsuGroupAvatar({super.key, required this.url, this.size = 44});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(size / 5);
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: radius),
      child: Icon(Icons.groups_outlined, color: scheme.onSecondaryContainer),
    );
    if (AppImage.isNoPicture(url)) return fallback;
    return AppImage(
      url: url,
      width: size,
      height: size,
      borderRadius: radius,
      placeholderColor: scheme.surfaceContainerHighest,
      errorWidget: (_) => fallback,
    );
  }
}

/// The groups directory in MyAnimeList's forum board look, most recently active first, with a
/// search field (450 ms after the typing stops). Pages and searches are kept (reopening the tab
/// sends nothing); pull to refresh reads Kitsu again.
class KitsuGroupsList extends StatefulWidget {
  final KitsuFeed feed;
  final void Function(KitsuGroup group) onOpenGroup;
  const KitsuGroupsList({super.key, required this.feed, required this.onOpenGroup});

  @override
  State<KitsuGroupsList> createState() => _KitsuGroupsListState();
}

class _KitsuGroupsListState extends State<KitsuGroupsList> with AutomaticKeepAliveClientMixin {
  final _groups = <KitsuGroup>[];
  final _seen = <String>{};
  final _search = TextEditingController();
  Timer? _debounce;
  int? _next = 0;
  bool _loading = false;
  bool _loaded = false;
  bool _failed = false;
  String _query = '';
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _reset({bool force = false}) {
    _generation++;
    _groups.clear();
    _seen.clear();
    _next = 0;
    _loading = false;
    _loaded = false;
    _failed = false;
    return _load(force: force);
  }

  Future<void> _load({bool force = false}) async {
    final offset = _next;
    if (_loading || offset == null) return;
    final generation = _generation;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final page = await widget.feed.groups(offset: offset, query: _query, force: force);
      if (!mounted || generation != _generation) return;
      for (final g in page.groups) {
        if (_seen.add(g.id)) _groups.add(g);
      }
      _next = page.nextOffset;
      _loaded = true;
    } catch (_) {
      if (!mounted || generation != _generation) return;
      _failed = true;
    }
    if (mounted && generation == _generation) setState(() => _loading = false);
  }

  void _onQuery(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      final q = value.trim();
      if (!mounted || q == _query) return;
      _query = q;
      _reset();
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.extentAfter < 600) _load();
    return false;
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final number = NumberFormat.compact(locale: Intl.getCurrentLocale());
    final Widget body;
    if (_failed && _groups.isEmpty) {
      body = KitsuStateMessage(
        icon: Icons.cloud_off_outlined,
        title: s.Kc_Error_Title,
        actionLabel: s.Kc_Retry,
        onAction: _reset,
        top: true,
      );
    } else if (!_loaded) {
      body = const KitsuSkeleton(count: 8, rowHeight: 64, round: false);
    } else if (_groups.isEmpty) {
      body = RefreshIndicator(
        onRefresh: () => _reset(force: true),
        child: KitsuStateMessage(icon: Icons.groups_outlined, title: s.Kc_Empty, top: true),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: () => _reset(force: true),
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: _groups.length + 1,
            separatorBuilder: (_, __) => Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.5)),
            itemBuilder: (context, i) {
              if (i == _groups.length) {
                return KitsuListFooter(loading: _loading, failed: _failed, onRetry: _load);
              }
              final g = _groups[i];
              final tagline = g.tagline?.trim() ?? '';
              return InkWell(
                onTap: () => widget.onOpenGroup(g),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      KitsuGroupAvatar(url: g.avatarUrl),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(g.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                            if (tagline.isNotEmpty)
                              Text(tagline,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      KitsuStatChip(icon: Icons.person_outline, label: number.format(g.membersCount)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: _onQuery,
            onSubmitted: _onQuery,
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search),
              hintText: s.Kc_Group_Search,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
            ),
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}
