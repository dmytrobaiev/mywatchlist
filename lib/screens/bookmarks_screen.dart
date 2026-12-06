import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/cache/bookmarks.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/bookmarks/bookmark_card.dart';
import 'package:mywatchlist/widgets/bookmarks/bookmark_kind_info.dart';
import 'package:mywatchlist/widgets/bookmarks/bookmark_opener.dart';

enum _Sort { recent, title }

/// Saved items of the active tracker (anime, manga, and tracker-supported kinds).
///
/// Switching active account is switching app: only the active tracker's bookmarks are shown,
/// never mixed across trackers. Filters: one chip per kind that has items (with its count),
/// text search, sort. A list of forum topics only shows as rows (they have no picture),
/// anything else as a grid of covers. Removing shows an Undo. Open it with
/// `AppRoutes.openBookmarks`; other units save items through [Bookmarks].
class BookmarksScreen extends StatefulWidget {
  /// Optional tracker override for testing or explicit routing. When null, follows the
  /// active account from [AccountBloc] or [UserManager.instance.currentTracker].
  final AccountType? tracker;

  const BookmarksScreen({super.key, this.tracker});

  @override
  State<BookmarksScreen> createState() => _BookmarksScreenState();
}

class _BookmarksScreenState extends State<BookmarksScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  bool _searching = false;
  BookmarkKind? _kind;
  _Sort _sort = _Sort.recent;

  @override
  void initState() {
    super.initState();
    if (widget.tracker == null) {
      UserManager.instance.addListener(_onTrackerChanged);
    }
  }

  @override
  void didUpdateWidget(covariant BookmarksScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tracker == null && widget.tracker != null) {
      UserManager.instance.removeListener(_onTrackerChanged);
    } else if (oldWidget.tracker != null && widget.tracker == null) {
      UserManager.instance.addListener(_onTrackerChanged);
    }
  }

  void _onTrackerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    UserManager.instance.removeListener(_onTrackerChanged);
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  AccountBloc? _accountBlocOf(BuildContext context) {
    try {
      return BlocProvider.of<AccountBloc>(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  AccountType _resolveTracker(AccountType? blocTracker) {
    final explicit = widget.tracker;
    if (explicit != null && explicit != AccountType.none) return explicit;
    if (blocTracker != null && blocTracker != AccountType.none) {
      return blocTracker;
    }
    final current = UserManager.instance.currentTracker;
    if (current != AccountType.none) return current;
    return AccountType.myanimelist;
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) _search.clear();
    });
    if (_searching) _searchFocus.requestFocus();
  }

  Future<void> _remove(Bookmark b) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    await Bookmarks.remove(tracker: b.tracker, kind: b.kind, id: b.id);
    if (messenger == null || !messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(S.current.Bm_Removed),
        action: SnackBarAction(
          label: S.current.Bm_Undo,
          onPressed: () {
            unawaited(Bookmarks.add(b));
          },
        ),
      ));
  }

  Future<void> _confirmClear(AccountType activeTracker, int count) async {
    final trackerLabel = AppRoutes.trackerLabel(activeTracker);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(S.current.Bm_Clear_Title),
        content: Text(
          trackerLabel.isNotEmpty
              ? S.current.Bpt_Clear_Body(count, trackerLabel)
              : S.current.Bm_Clear_Body(count),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.current.Cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(S.current.Bm_Remove),
          ),
        ],
      ),
    );
    if (ok == true) {
      await Bookmarks.listenable.clear(tracker: activeTracker.name);
      if (mounted) {
        setState(() => _kind = null);
      }
    }
  }

  String _emptyBodyFor(AccountType tracker) {
    switch (tracker) {
      case AccountType.simkl:
        return S.current.Bpt_Empty_Body_Anime;
      case AccountType.anilist:
      case AccountType.kitsu:
        return S.current.Bpt_Empty_Body_Media;
      case AccountType.myanimelist:
      case AccountType.none:
        return S.current.Bm_Empty_Body;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bloc = widget.tracker == null ? _accountBlocOf(context) : null;
    if (bloc != null) {
      return BlocSelector<AccountBloc, AccountState, AccountType?>(
        bloc: bloc,
        selector: (state) =>
            state is AccountLoaded ? state.selectedAccountType : null,
        builder: (context, blocTracker) =>
            _buildForTracker(context, _resolveTracker(blocTracker)),
      );
    }
    return _buildForTracker(context, _resolveTracker(null));
  }

  Widget _buildForTracker(BuildContext context, AccountType activeTracker) {
    final store = Bookmarks.listenable;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final all = store.forTracker(activeTracker.name);
        final kinds = visibleBookmarkKinds(activeTracker, all);
        // A filter whose items are all gone stops applying instead of showing nothing.
        final kind = kinds.contains(_kind) ? _kind : null;
        final query = _search.text.trim().toLowerCase();
        final shown = all.where((b) {
          if (kind != null && b.kind != kind) return false;
          if (query.isNotEmpty && !b.title.toLowerCase().contains(query)) {
            return false;
          }
          return true;
        }).toList();
        if (_sort == _Sort.title) {
          shown.sort(
              (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        }
        return Scaffold(
          appBar: _buildAppBar(activeTracker, all.length),
          body: !store.loaded
              ? const Center(child: CircularProgressIndicator())
              : all.isEmpty
                  ? _Empty(
                      icon: Icons.bookmark_outline,
                      title: S.current.Bm_Empty_Title,
                      subtitle: _emptyBodyFor(activeTracker),
                    )
                  : Column(
                      children: [
                        _Filters(
                          all: all,
                          kinds: kinds,
                          kind: kind,
                          onKind: (k) => setState(() => _kind = k),
                        ),
                        Expanded(
                          child: shown.isEmpty
                              ? _Empty(
                                  icon: Icons.search_off,
                                  title: query.isNotEmpty
                                      ? S.current.Bm_No_Match
                                      : S.current.Bm_Empty_Kind(
                                          kind?.label ?? ''),
                                )
                              : shown.every((b) => b.kind.listsAsRows)
                                  ? _Rows(
                                      items: shown,
                                      onOpen: (b) =>
                                          unawaited(openBookmark(context, b)),
                                      onRemove: (b) => unawaited(_remove(b)),
                                    )
                                  : _Grid(
                                      items: shown,
                                      onOpen: (b) =>
                                          unawaited(openBookmark(context, b)),
                                      onRemove: (b) => unawaited(_remove(b)),
                                    ),
                        ),
                      ],
                    ),
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(AccountType activeTracker, int total) {
    final theme = Theme.of(context);
    final trackerLabel = AppRoutes.trackerLabel(activeTracker);
    final subtitleParts = [
      if (trackerLabel.isNotEmpty) trackerLabel,
      if (total > 0) S.current.Bm_Count(total),
    ];
    final subtitle = subtitleParts.join(' · ');
    return AppBar(
      title: _searching
          ? TextField(
              controller: _search,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: S.current.Bm_Search_Hint,
                border: InputBorder.none,
              ),
              onChanged: (_) => setState(() {}),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(S.current.Bookmarks),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
      actions: [
        if (total > 0)
          IconButton(
            tooltip: _searching ? S.current.Bm_Clear_Search : S.current.Search,
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: _toggleSearch,
          ),
        if (total > 0)
          PopupMenuButton<Object>(
            tooltip: S.current.Show_Menu,
            onSelected: (v) {
              if (v is _Sort) {
                setState(() => _sort = v);
              } else {
                unawaited(_confirmClear(activeTracker, total));
              }
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem<Object>(
                value: _Sort.recent,
                checked: _sort == _Sort.recent,
                child: Text(S.current.Bm_Sort_Recent),
              ),
              CheckedPopupMenuItem<Object>(
                value: _Sort.title,
                checked: _sort == _Sort.title,
                child: Text(S.current.Bm_Sort_Title),
              ),
              const PopupMenuDivider(),
              PopupMenuItem<Object>(
                value: 'clear',
                child: Text(S.current.Bm_Clear_All),
              ),
            ],
          ),
      ],
    );
  }
}

class _Filters extends StatelessWidget {
  final List<Bookmark> all;
  final List<BookmarkKind> kinds;
  final BookmarkKind? kind;
  final ValueChanged<BookmarkKind?> onKind;

  const _Filters({
    required this.all,
    required this.kinds,
    required this.kind,
    required this.onKind,
  });

  @override
  Widget build(BuildContext context) {
    if (kinds.length <= 1) return const SizedBox.shrink();
    final chips = <Widget>[
      ChoiceChip(
        label: Text(S.current.Bm_All),
        selected: kind == null,
        onSelected: (_) => onKind(null),
      ),
      for (final k in kinds)
        ChoiceChip(
          avatar: Icon(k.icon, size: 18),
          label: Text('${k.label} · ${all.where((b) => b.kind == k).length}'),
          selected: kind == k,
          onSelected: (_) => onKind(kind == k ? null : k),
        ),
    ];
    return SizedBox(
      height: 48,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        scrollDirection: Axis.horizontal,
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => chips[i],
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  final List<Bookmark> items;
  final ValueChanged<Bookmark> onOpen;
  final ValueChanged<Bookmark> onRemove;

  const _Grid({
    required this.items,
    required this.onOpen,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 160,
        mainAxisSpacing: 14,
        crossAxisSpacing: 12,
        childAspectRatio: 0.52,
      ),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final b = items[i];
        return BookmarkCard(
          key: ValueKey(b.key),
          bookmark: b,
          onTap: () => onOpen(b),
          onRemove: () => onRemove(b),
        );
      },
    );
  }
}

/// Picture-less bookmarks (forum topics) as rows, like DailyAL's forum topic list.
class _Rows extends StatelessWidget {
  final List<Bookmark> items;
  final ValueChanged<Bookmark> onOpen;
  final ValueChanged<Bookmark> onRemove;

  const _Rows({
    required this.items,
    required this.onOpen,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 24),
      itemCount: items.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
      itemBuilder: (_, i) {
        final b = items[i];
        return BookmarkRow(
          key: ValueKey(b.key),
          bookmark: b,
          onTap: () => onOpen(b),
          onRemove: () => onRemove(b),
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;

  const _Empty({required this.icon, required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 36, color: colors.onPrimaryContainer),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
