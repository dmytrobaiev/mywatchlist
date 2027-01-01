import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';

/// Pages of one list of the title page (characters, staff, recommendations): the page asks
/// for more when its scroll nears the end ([loadMore] does nothing while a page loads or
/// after the last one).
class AnilistPager<T> extends ChangeNotifier {
  AnilistPager(this._loader);

  /// A pager whose first page is already there ([first], read with the title page): it asks
  /// only for the next ones.
  AnilistPager.seeded(this._loader, {required List<T> first, required bool hasNext}) {
    if (first.isEmpty) return; // nothing read yet: the pager starts at page 1
    items.addAll(first);
    _page = 1;
    this.hasNext = hasNext;
  }

  final Future<AnilistPeoplePage<T>> Function(int page) _loader;
  final List<T> items = [];
  int _page = 0;
  bool hasNext = true;
  bool loading = false;
  Object? error;
  bool _disposed = false;

  bool get started => _page > 0 || loading;

  Future<void> loadMore() async {
    if (loading || !hasNext || _disposed) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final page = await _loader(_page + 1);
      if (_disposed) return;
      _page++;
      items.addAll(page.items);
      hasNext = page.hasNext && page.items.isNotEmpty;
    } catch (e) {
      if (_disposed) return;
      error = e;
    }
    loading = false;
    notifyListeners();
  }

  /// Replaces [old] by [now] (a vote).
  void replace(T old, T now) {
    final i = items.indexOf(old);
    if (i < 0) return;
    items[i] = now;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The rows of an [AnilistPager] as slivers: a list (or a grid with [gridWidth]), then a
/// spinner, Retry, or [empty] when there is nothing at all.
class AnilistPagerSliver<T> extends StatelessWidget {
  const AnilistPagerSliver({
    super.key,
    required this.pager,
    required this.itemBuilder,
    required this.empty,
    this.gridWidth,
    this.gridHeight,
  });

  final AnilistPager<T> pager;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final String empty;
  final double? gridWidth;
  final double? gridHeight;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: pager,
      builder: (context, _) {
        final items = pager.items;
        final footer = pager.loading
            ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            : pager.error != null
                ? AnilistTabMessage(text: S.of(context).Amp_Load_Failed, onRetry: pager.loadMore)
                : items.isEmpty && !pager.hasNext
                    ? AnilistTabMessage(text: empty)
                    : const SizedBox(height: 96);
        final body = gridWidth == null
            ? SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: itemBuilder(context, items[i]),
                ),
              )
            : SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: gridWidth!,
                    mainAxisExtent: gridHeight,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) => itemBuilder(context, items[i]),
                ),
              );
        return SliverMainAxisGroup(slivers: [body, SliverToBoxAdapter(child: footer)]);
      },
    );
  }
}

/// A centred line of a tab (empty state, error with Retry).
class AnilistTabMessage extends StatelessWidget {
  const AnilistTabMessage({super.key, required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Column(
        children: [
          Text(text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          if (onRetry != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.tonal(onPressed: onRetry, child: Text(S.of(context).Alp_Retry)),
            ),
        ],
      ),
    );
  }
}

/// A "view all" screen of the title page (characters, staff, recommendations): [pager]'s rows
/// page on as the list nears its end; [header] above them (the voice actor language), [actions]
/// in the app bar.
class AnilistPagedScreen<T> extends StatelessWidget {
  const AnilistPagedScreen({
    super.key,
    required this.title,
    required this.pager,
    required this.itemBuilder,
    required this.empty,
    this.header,
    this.actions = const [],
    this.gridWidth,
    this.gridHeight,
  });

  final String title;
  final AnilistPager<T> pager;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final String empty;
  final Widget? header;
  final List<Widget> actions;
  final double? gridWidth;
  final double? gridHeight;

  @override
  Widget build(BuildContext context) {
    if (!pager.started) pager.loadMore();
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: actions),
      body: NotificationListener<ScrollMetricsNotification>(
        // A first page (seeded) that does not fill the screen asks for the next one.
        onNotification: (n) {
          if (n.depth == 0 && n.metrics.extentAfter < 600) pager.loadMore();
          return false;
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.depth == 0 && n.metrics.extentAfter < 600) pager.loadMore();
            return false;
          },
          child: CustomScrollView(
            slivers: [
              if (header != null) SliverToBoxAdapter(child: header),
              AnilistPagerSliver<T>(
                pager: pager,
                itemBuilder: itemBuilder,
                empty: empty,
                gridWidth: gridWidth,
                gridHeight: gridHeight,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
