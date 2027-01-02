import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences.dart' show SimklTmdbFeedLabel;
import 'package:mywatchlist/widgets/Simkl/home/simkl_home_tmdb.dart' show simklTmdbHomeCard;
import 'package:mywatchlist/widgets/Simkl/person/simkl_tmdb_person_card.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeMessage;

/// The whole TMDB list [feed] (the "View all" of a TMDB home section): a grid of posters for
/// movies and shows, a list of people for the people lists. The next page loads when the end
/// comes near.
class SimklTmdbFeedPage extends StatefulWidget {
  const SimklTmdbFeedPage({super.key, required this.feed, this.title, this.client});

  final SimklTmdbFeed feed;

  /// The section's title; the list's name when null.
  final String? title;

  /// Test hook; defaults to [SimklTmdbClient.instance].
  final SimklTmdbClient? client;

  @override
  State<SimklTmdbFeedPage> createState() => _SimklTmdbFeedPageState();
}

class _SimklTmdbFeedPageState extends State<SimklTmdbFeedPage> {
  final ScrollController _scroll = ScrollController();
  final List<SimklTmdbListItem> _items = [];
  final Set<String> _seen = {};
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  bool _failed = false;

  SimklTmdbClient get _client => widget.client ?? SimklTmdbClient.instance;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _next();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    // After a failure only the retry button asks again, not every scroll tick.
    if (!_scroll.hasClients || _failed) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 600) _next();
  }

  Future<void> _next() async {
    if (_loading || !_hasMore) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    final answer = await _client.feed(widget.feed, page: _page + 1);
    if (!mounted) return;
    if (answer == null) {
      setState(() {
        _loading = false;
        _failed = true;
      });
      return;
    }
    setState(() {
      _loading = false;
      _page = answer.page;
      _hasMore = answer.hasMore;
      for (final item in answer.items) {
        if (_seen.add('${item.type.name}:${item.id}')) _items.add(item);
      }
    });
    // A short first page may not fill the screen: keep going until it scrolls.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients && _scroll.position.maxScrollExtent <= 0) _next();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final title = widget.title ?? widget.feed.label;
    final Widget body;
    if (_items.isEmpty && _failed) {
      body = ListView(children: [
        const SizedBox(height: 12),
        HomeMessage(
          icon: Icons.cloud_off_outlined,
          text: s.Hw_Section_Failed,
          actionLabel: s.Skpe_Retry,
          onAction: _next,
        ),
      ]);
    } else if (_items.isEmpty && !_hasMore) {
      body = ListView(children: [
        const SizedBox(height: 12),
        HomeMessage(icon: Icons.movie_filter_outlined, text: s.Sk_Feed_Empty),
      ]);
    } else if (_items.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = CustomScrollView(
        controller: _scroll,
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          if (widget.feed.isPeople)
            SliverList.builder(
              itemCount: _items.length,
              itemBuilder: (context, i) => SimklTmdbPersonTile(
                key: ValueKey('tmdb-person:${_items[i].id}'),
                person: _items[i],
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 140,
                  childAspectRatio: 2 / 3,
                  mainAxisSpacing: 8,
                ),
                itemCount: _items.length,
                itemBuilder: (context, i) => simklTmdbHomeCard(context, _items[i]),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + MediaQuery.paddingOf(context).bottom),
              child: Center(
                child: _loading
                    ? const CircularProgressIndicator()
                    : _failed
                        ? TextButton.icon(
                            onPressed: _next,
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(s.Skpe_Retry),
                          )
                        : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      );
    }
    return Scaffold(appBar: AppBar(title: Text(title)), body: body);
  }
}
