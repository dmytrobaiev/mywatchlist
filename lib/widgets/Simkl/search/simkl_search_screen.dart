import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar.dart' show simklListById;
import 'package:mywatchlist/widgets/Simkl/search/simkl_search_controller.dart';
import 'package:mywatchlist/widgets/Simkl/search/simkl_search_history.dart';
import 'package:mywatchlist/widgets/Simkl/search/simkl_search_widgets.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart' show openSimklMedia;
import 'package:mywatchlist/widgets/Simkl/simkl_states.dart' show simklSignedIn;
import 'package:mywatchlist/widgets/home/home_sections.dart';

export 'package:mywatchlist/widgets/Simkl/search/simkl_search_controller.dart' show SimklSearchKind;

/// Standalone Simkl search screen opened by the app bar search action when Simkl is active.
///
/// Shares [SimklSearchController], debouncing, kind filtering, recent Simkl history
/// (`simkl_search_history_v1`), and result rendering with [SimklExplorePage].
/// Tapping any result opens the native [SimklMediaPage].
class SimklSearchScreen extends StatefulWidget {
  const SimklSearchScreen({
    super.key,
    this.initialQuery,
    this.initialKind = SimklSearchKind.all,
    this.service,
    this.listService,
    this.history,
    this.onOpenMedia,
  });

  /// Optional query prefilled and searched immediately on open.
  final String? initialQuery;

  /// Optional initial kind filter (defaults to [SimklSearchKind.all]).
  final SimklSearchKind initialKind;

  /// Optional discover service override for tests; defaults to [SimklDiscoverService.instance].
  final SimklDiscoverService? service;

  /// Optional list service override for tests; loads "in my list" badges when provided or signed in.
  final SimklListService? listService;

  /// Optional search history store override for tests; defaults to [SimklSearchHistory.instance].
  final SimklSearchHistory? history;

  /// Optional result-tap override; defaults to opening the native [SimklMediaPage].
  final void Function(BuildContext context, SimklMedia media)? onOpenMedia;

  @override
  State<SimklSearchScreen> createState() => _SimklSearchScreenState();
}

class _SimklSearchScreenState extends State<SimklSearchScreen> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  late final SimklSearchController _search;
  bool _gridView = false;

  SimklSearchHistory get _history => widget.history ?? SimklSearchHistory.instance;

  @override
  void initState() {
    super.initState();
    _search = SimklSearchController(
      service: widget.service,
      history: _history,
      initialKind: widget.initialKind,
    );
    unawaited(_history.load());
    if (widget.listService != null || (simklSignedIn && widget.service == null)) {
      unawaited(simklListById(service: widget.listService).then((list) {
        if (mounted && list.isNotEmpty) _search.setListById(list);
      }));
    }
    final initial = widget.initialQuery?.trim();
    if (initial != null && initial.isNotEmpty) {
      _textController.text = initial;
      unawaited(_search.search(initial));
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _selectHistory(String query) {
    _textController.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    _focusNode.unfocus();
    unawaited(_search.submit(query));
  }

  void _clearSearch() {
    _textController.clear();
    _search.clear();
  }

  void _openMedia(SimklMedia media) {
    _search.recordCurrentQuery();
    final custom = widget.onOpenMedia;
    if (custom != null) {
      custom(context, media);
      return;
    }
    unawaited(openSimklMedia(context, media, service: _search.service));
  }

  Future<void> _onRefresh() => _search.retry();

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.Sks_Title),
        actions: [
          ListenableBuilder(
            listenable: _search,
            builder: (context, _) {
              if (!_search.isActive) return const SizedBox.shrink();
              return IconButton(
                tooltip: _gridView ? s.Sks_View_List : s.Sks_View_Grid,
                icon: Icon(_gridView ? Icons.view_list_rounded : Icons.grid_view_rounded),
                onPressed: () => setState(() => _gridView = !_gridView),
              );
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _onRefresh,
        notificationPredicate: (_) => _search.isActive,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(15, 8, 15, 8),
                child: SimklSearchField(
                  controller: _textController,
                  focusNode: _focusNode,
                  autofocus: (widget.initialQuery?.trim().isEmpty ?? true),
                  onChanged: _search.onQueryChanged,
                  onSubmitted: (value) {
                    _focusNode.unfocus();
                    unawaited(_search.submit(value));
                  },
                  onClear: _clearSearch,
                ),
              ),
            ),
            ListenableBuilder(
              listenable: _search,
              builder: (context, _) => SliverToBoxAdapter(
                child: SimklSearchFilterBar(controller: _search),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 6)),
            ListenableBuilder(
              listenable: _search,
              builder: (context, _) => _search.isActive
                  ? SliverMainAxisGroup(
                      slivers: buildSimklSearchResultSlivers(
                        context,
                        controller: _search,
                        onTap: _openMedia,
                        gridView: _gridView,
                      ),
                    )
                  : SliverToBoxAdapter(
                      child: _IdleBody(
                        history: _history,
                        onSelect: _selectHistory,
                      ),
                    ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom),
            ),
          ],
        ),
      ),
    );
  }
}

class _IdleBody extends StatelessWidget {
  const _IdleBody({
    required this.history,
    required this.onSelect,
  });

  final SimklSearchHistory history;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        if (history.queries.isEmpty) {
          return HomeMessage(
            icon: Icons.search_rounded,
            text: S.of(context).Sks_Empty_Hint,
          );
        }
        return SimklSearchHistorySection(
          history: history,
          onSelect: onSelect,
        );
      },
    );
  }
}
