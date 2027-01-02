import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/home/music_home_sections.dart';
import 'package:mywatchlist/screens/music/home/music_search_results.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

/// The music home (opened from the home header's music icon): a search of songs, anime,
/// artists and franchises, and without a query the radios, the seasons, the user's library,
/// the songs of their list and AnimeThemes' popular songs.
class MusicHomeScreen extends StatefulWidget {
  const MusicHomeScreen({super.key});

  /// Pause after the last key before searching.
  static const Duration debounce = Duration(milliseconds: 350);

  /// Letters needed before a search.
  static const int minLength = 2;

  @override
  State<MusicHomeScreen> createState() => _MusicHomeScreenState();
}

class _MusicHomeScreenState extends State<MusicHomeScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;

  /// Bumped on every search (and when the query is cleared): a late answer is dropped.
  int _seq = 0;
  MusicSearchResult? _result;
  bool _searching = false;
  bool _failed = false;

  bool get _hasQuery => _controller.text.trim().length >= MusicHomeScreen.minLength;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    final q = text.trim();
    if (q.length < MusicHomeScreen.minLength) {
      _seq++;
      setState(() {
        _result = null;
        _searching = false;
        _failed = false;
      });
      return;
    }
    setState(() {});
    _debounce = Timer(MusicHomeScreen.debounce, () => unawaited(_search(q)));
  }

  Future<void> _search(String q) async {
    final seq = ++_seq;
    setState(() {
      _searching = true;
      _failed = false;
    });
    try {
      final result = await MusicService.instance.search(q);
      if (!mounted || seq != _seq) return;
      setState(() {
        _result = result;
        _searching = false;
      });
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _searching = false;
        _failed = true;
      });
    }
  }

  void _clear() {
    _controller.clear();
    _onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final searching = _hasQuery;
    return PopScope(
      canPop: _controller.text.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clear();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.Music_Title),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(64),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SearchBar(
                key: const ValueKey('music-search'),
                controller: _controller,
                focusNode: _focus,
                hintText: s.Mh_Search_Hint,
                elevation: const WidgetStatePropertyAll(0),
                leading: const Icon(Icons.search_rounded),
                trailing: [
                  if (_controller.text.isNotEmpty)
                    IconButton(
                      tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                      onPressed: _clear,
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
                textInputAction: TextInputAction.search,
                onChanged: _onChanged,
                onSubmitted: (q) {
                  if (q.trim().length < MusicHomeScreen.minLength) return;
                  _debounce?.cancel();
                  unawaited(_search(q.trim()));
                },
              ),
            ),
          ),
        ),
        body: Stack(
          children: [
            // The home stays built under the results, so clearing the search shows it at once.
            Offstage(offstage: searching, child: TickerMode(enabled: !searching, child: const _MusicHome())),
            if (searching) _results(),
          ],
        ),
      ),
    );
  }

  Widget _results() {
    final result = _result;
    return Column(
      children: [
        if (_searching) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _failed
              ? MusicLoadError(onRetry: () => unawaited(_search(_controller.text.trim())))
              : result == null
                  ? const SizedBox.shrink()
                  : MusicSearchResults(result: result),
        ),
      ],
    );
  }
}

/// The music home without a query.
class _MusicHome extends StatelessWidget {
  const _MusicHome();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // One scroll view built at once: the sections keep what they loaded while scrolling.
    return SingleChildScrollView(
      // Room for the app's floating player.
      padding: const EdgeInsets.only(bottom: 96),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const MusicQuickActions(),
          const MusicLibrarySections(),
          const MusicFromYourList(),
          const MusicPopularSection(),
          const MusicSeasonsSection(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
            child: Text(
              S.current.Music_Source,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
