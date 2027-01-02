import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/apps/anilist/anilist_top_bar.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_thread_tile.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_activity_feed.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_reviews_feed.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_thread_composer.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_forum_common.dart';

/// The AniList forum on MyAnimeList's forum layout: a page of its own (normal app bar with a
/// back button) with the tabs Forum (threads by sort, category, subscribed, search; a thread
/// opens in the app) and Activity (the Following / Global feed, post a status). The app bar
/// menu also opens the latest reviews and the new thread editor.
///
/// With [mediaId] it is the forum of one title (no Activity tab). With [embedded] it is the
/// AniList app's "Forum" tab: the forum alone under the AniList app bar.
class AnilistForumPage extends StatefulWidget {
  const AnilistForumPage({
    super.key,
    this.service,
    this.initialTab = 0,
    this.mediaId,
    this.standalone = true,
    this.embedded = false,
  });

  /// Kept for older callers: every non-embedded forum is a pushed page with its own app bar.
  final bool standalone;

  /// The AniList app's "Forum" tab: the forum alone (the activity feed is on its home), under
  /// the AniList app bar.
  final bool embedded;

  final AnilistSocialService? service;

  /// 0 = Forum, 1 = Activity.
  final int initialTab;
  final int? mediaId;

  @override
  State<AnilistForumPage> createState() => _AnilistForumPageState();
}

class _AnilistForumPageState extends State<AnilistForumPage> with SingleTickerProviderStateMixin {
  bool get _single => widget.mediaId != null || widget.embedded;

  late final TabController _tabs = TabController(
    length: _single ? 1 : 2,
    vsync: this,
    initialIndex: _single ? 0 : widget.initialTab.clamp(0, 1),
  );

  AnilistSocialService get _service => widget.service ?? AnilistSocialService.instance;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _menu(_ForumAction action) {
    switch (action) {
      case _ForumAction.reviews:
        openAnilistReviews(context);
      case _ForumAction.newThread:
        openAnilistThreadComposer(
          context,
          mediaIds: [if (widget.mediaId != null) widget.mediaId!],
          service: _service,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final single = _single;
    final menu = PopupMenuButton<_ForumAction>(
      tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
      onSelected: _menu,
      itemBuilder: (_) => [
        if (widget.mediaId == null)
          PopupMenuItem(value: _ForumAction.reviews, child: Text(s.Als_Latest_Reviews)),
        if (_service.signedIn)
          PopupMenuItem(value: _ForumAction.newThread, child: Text(s.Als_New_Thread)),
      ],
    );
    final body = TabBarView(
      controller: _tabs,
      children: [
        AnilistThreadList(service: widget.service, mediaId: widget.mediaId),
        if (!single) _KeepAlive(child: AnilistActivityFeed(service: widget.service)),
      ],
    );
    if (widget.embedded) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          children: [
            AppBar(
              automaticallyImplyLeading: false,
              backgroundColor: Colors.transparent,
              centerTitle: false,
              title: Text(s.Hw_Tab_Forum),
              actions: [menu, const AnilistBarActions(showSearch: false)],
            ),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(s.Al_Forum_Title),
        actions: [menu],
        bottom: single
            ? null
            : TabBar(
                controller: _tabs,
                tabs: [Tab(text: s.Als_Tab_Forum), Tab(text: s.Als_Activity)],
              ),
      ),
      body: body,
    );
  }
}

enum _ForumAction { reviews, newThread }

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Forum threads with their filters: sort chips, category, "Subscribed" (signed in) and a
/// search field; page by page with pull to refresh.
class AnilistThreadList extends StatefulWidget {
  const AnilistThreadList({super.key, this.service, this.mediaId});

  final AnilistSocialService? service;
  final int? mediaId;

  @override
  State<AnilistThreadList> createState() => _AnilistThreadListState();
}

class _AnilistThreadListState extends State<AnilistThreadList>
    with AutomaticKeepAliveClientMixin {
  /// AniList `ThreadSort` values, in chip order.
  static const _sorts = ['REPLIED_AT_DESC', 'ID_DESC', 'VIEW_COUNT_DESC', 'REPLY_COUNT_DESC'];

  final List<AnilistThread> _threads = [];
  final _search = TextEditingController();
  Timer? _debounce;
  late AnilistThreadFilter _filter = AnilistThreadFilter(mediaId: widget.mediaId);
  bool _searching = false;
  int _page = 0;
  int _generation = 0;
  bool _loading = false;
  bool _hasNext = true;
  Object? _error;

  AnilistSocialService get _service => widget.service ?? AnilistSocialService.instance;

  @override
  bool get wantKeepAlive => true;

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

  String _label(String sort, S s) => switch (sort) {
        'ID_DESC' => s.Al_Forum_Newest,
        'VIEW_COUNT_DESC' => s.Al_Forum_Most_Viewed,
        'REPLY_COUNT_DESC' => s.Al_Forum_Most_Replied,
        _ => s.Al_Forum_Recent,
      };

  void _reset() {
    _generation++;
    _threads.clear();
    _page = 0;
    _hasNext = true;
    _loading = false;
    _error = null;
  }

  void _setFilter(AnilistThreadFilter filter) {
    if (filter == _filter) return;
    setState(() {
      _filter = filter;
      _reset();
    });
    _load();
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      final query = text.trim();
      _setFilter(_filter.copyWith(search: () => query.isEmpty ? null : query));
    });
  }

  void _toggleSearch() {
    setState(() => _searching = !_searching);
    if (!_searching && _search.text.isNotEmpty) {
      _search.clear();
      _setFilter(_filter.copyWith(search: () => null));
    }
  }

  Future<void> _refresh() async {
    setState(_reset);
    await _load();
  }

  Future<void> _load() async {
    if (_loading || !_hasNext) return;
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _service.threads(_filter, page: _page + 1);
      if (!mounted || generation != _generation) return;
      final known = {for (final t in _threads) t.id};
      setState(() {
        _page++;
        _threads.addAll(page.items.where((t) => !known.contains(t.id)));
        _hasNext = page.hasNext && page.items.isNotEmpty;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _pickCategory() async {
    final s = S.of(context);
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        builder: (context, controller) => ListView(
          controller: controller,
          children: [
            ListTile(
              title: Text(s.Als_All_Categories),
              selected: _filter.categoryId == null,
              onTap: () => Navigator.of(context).pop(0),
            ),
            for (final c in AnilistForumCategory.all)
              ListTile(
                title: Text(anilistCategoryName(c)),
                selected: _filter.categoryId == c.id,
                onTap: () => Navigator.of(context).pop(c.id),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    _setFilter(_filter.copyWith(categoryId: () => picked == 0 ? null : picked));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = S.of(context);
    final category = _filter.categoryId == null
        ? null
        : AnilistForumCategory.all.where((c) => c.id == _filter.categoryId).firstOrNull;
    final scheme = Theme.of(context).colorScheme;
    final filters = SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _searching ? MaterialLocalizations.of(context).closeButtonTooltip : s.Search,
            onPressed: _toggleSearch,
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
          ),
          const SizedBox(width: 4),
          // The sort as MyAnimeList's pill: the current order, a menu for the others.
          PopupMenuButton<String>(
            key: const ValueKey('anilist-forum-sort'),
            tooltip: s.Sort,
            initialValue: _filter.sort,
            onSelected: (sort) => _setFilter(_filter.copyWith(sort: sort)),
            itemBuilder: (_) => [
              for (final sort in _sorts) PopupMenuItem(value: sort, child: Text(_label(sort, s))),
            ],
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.sort_rounded, size: 18, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Text(_label(_filter.sort, s), style: Theme.of(context).textTheme.labelLarge),
                  Icon(Icons.arrow_drop_down_rounded, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (widget.mediaId == null) ...[
            FilterChip(
              label: Text(category == null ? s.Als_Categories : anilistCategoryName(category)),
              selected: category != null,
              showCheckmark: false,
              avatar: const Icon(Icons.category_outlined, size: 18),
              onSelected: (_) => _pickCategory(),
            ),
            const SizedBox(width: 8),
          ],
          if (_service.signedIn)
            FilterChip(
              label: Text(s.Als_Subscribed),
              selected: _filter.subscribed,
              onSelected: (on) => _setFilter(_filter.copyWith(subscribed: on)),
            ),
        ],
      ),
    );

    return Column(
      children: [
        filters,
        if (_searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _search,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: _onSearch,
              onSubmitted: _onSearch,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                hintText: s.Als_Search_Threads,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
        Expanded(child: _body(s)),
      ],
    );
  }

  Widget _body(S s) {
    if (_threads.isEmpty) {
      if (_loading) return const AnilistSkeleton(count: 8, rowHeight: 68);
      if (_error != null) {
        return AnilistMessage(
          icon: Icons.cloud_off_outlined,
          title: anilistErrorText(_error!),
          onRetry: _load,
        );
      }
      return RefreshIndicator(
        onRefresh: _refresh,
        child: AnilistMessage(icon: Icons.forum_outlined, title: s.Fc_Topics_Empty_Title),
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 500) _load();
        return false;
      },
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView.builder(
          itemCount: _threads.length + 1,
          itemBuilder: (context, i) {
            if (i < _threads.length) {
              return AnilistThreadTile(key: ValueKey(_threads[i].id), thread: _threads[i]);
            }
            return AnilistPageFooter(loading: _loading, failed: _error != null, onRetry: _load);
          },
        ),
      ),
    );
  }
}
