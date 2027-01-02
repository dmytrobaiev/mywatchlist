import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:graphview/GraphView.dart';
import 'package:mywatchlist/constants/constants.dart' show showToast;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/relations/anilist_relations_routes.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart' show anilistMediaType;
import 'package:mywatchlist/services/api/Anilist/anilist_relations_service.dart';
import 'package:mywatchlist/utils/gallery_saver.dart';
import 'package:mywatchlist/widgets/Anilist/relations/anilist_graph_node.dart';
import 'package:mywatchlist/widgets/Anilist/relations/anilist_relations_helpers.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/select/select.dart';
import 'package:mywatchlist/widgets/graph/anime_graph_data.dart';
import 'package:mywatchlist/widgets/graph/graph_share.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Relations the graph draws, as MAL's graph walk follows them (`AnimeGraphBuilder`): `other`
/// only from the opened title, `character` never. AniList also has the other media type's
/// titles (`source`, `adaptation`, a manga `alternative_version` or `spin_off`): those are
/// drawn from the first title that reaches them, as any other node.
const Set<String> _graphFollowed = {
  'alternative_setting',
  'sequel',
  'prequel',
  'alternative_version',
  'side_story',
  'parent_story',
  'summary',
  'full_story',
  'contains',
  'spin_off',
  'source',
  'adaptation',
};

bool _graphValid(String word, {required bool includeOthers}) =>
    _graphFollowed.contains(word) || (includeOthers && word == 'other');

/// The edges of the graph, walked from [rootId] over the franchise's relations with MAL's
/// algorithm (`AnimeGraphBuilder`, mwl-rust-api's `get_related_anime_with_graph`): a title's
/// relations to titles that are not nodes yet, then its neighbours' relations to titles still
/// unknown, each walked in turn. A relation to a title already placed is not drawn, so
/// AniList's reverse relation (B → A `prequel` for A → B `sequel`) and the light novel every
/// season points to appear once. One edge per pair of titles.
List<AnilistRelationEdge> anilistGraphEdges(AnilistFranchiseGraph graph, int rootId) {
  final from = <int, List<AnilistRelationEdge>>{};
  for (final e in graph.edges) {
    if (e.fromId == e.toId || !graph.nodes.containsKey(e.fromId) || !graph.nodes.containsKey(e.toId)) continue;
    from.putIfAbsent(e.fromId, () => []).add(e);
  }
  final placed = <int>{};
  final result = <AnilistRelationEdge>[];
  final pairs = <(int, int)>{};

  List<AnilistRelationEdge> edgesOf(int id, {required bool includeOthers}) => [
        for (final e in from[id] ?? const <AnilistRelationEdge>[])
          if (_graphValid(e.relationType, includeOthers: includeOthers)) e,
      ];
  List<AnilistRelationEdge> unvisited(List<AnilistRelationEdge> list) => [
        for (final e in list)
          if (!placed.contains(e.toId)) e,
      ];
  void add(AnilistRelationEdge e) {
    final pair = e.fromId < e.toId ? (e.fromId, e.toId) : (e.toId, e.fromId);
    if (pairs.add(pair)) result.add(e);
  }

  void visit(int id, {required bool includeOthers}) {
    placed.add(id);
    final ring = unvisited(edgesOf(id, includeOthers: includeOthers));
    final combined = [
      for (final e in ring) ...edgesOf(e.toId, includeOthers: false),
    ];
    ring.forEach(add);
    placed.addAll(ring.map((e) => e.toId));
    for (final e in unvisited(combined)) {
      add(e);
      if (placed.contains(e.toId)) continue; // reached meanwhile: already walked
      visit(e.toId, includeOthers: false);
    }
  }

  if (graph.nodes.containsKey(rootId)) visit(rootId, includeOthers: true);
  return result;
}

/// The relation graph data of an AniList franchise, as MAL's graph: the titles reached from
/// [rootId] (the opened title; the franchise's root by default) through [anilistGraphEdges].
AnimeGraphData anilistGraphData(AnilistFranchiseGraph graph, {int? rootId}) {
  final root = rootId != null && graph.nodes.containsKey(rootId) ? rootId : graph.rootId;
  final walked = anilistGraphEdges(graph, root);
  final ids = <int>{root, for (final e in walked) ...[e.fromId, e.toId]};
  final nodes = <int, GraphNodeData>{
    for (final n in graph.nodes.values)
      if (ids.contains(n.id))
        n.id: GraphNodeData(
          id: n.id,
          title: n.title,
          imageUrl: n.posterUrl,
          mediaType: anilistMediaType(n.format),
          status: switch (n.status) {
            'FINISHED' => 'finished_airing',
            'RELEASING' => 'currently_airing',
            'NOT_YET_RELEASED' => 'not_yet_aired',
            _ => null,
          },
          year: n.date.year,
          season: !n.isAnime ? null : switch (n.date.month) {
            1 || 2 || 3 => 'winter',
            4 || 5 || 6 => 'spring',
            7 || 8 || 9 => 'summer',
            10 || 11 || 12 => 'fall',
            _ => null,
          },
        ),
  };
  final edges = [
    for (final e in walked) GraphEdgeData(e.fromId, e.toId, GraphRelation.parse(e.relationType)),
  ];
  return AnimeGraphData(nodes, edges, complete: graph.complete, rateLimited: graph.rateLimited);
}

enum _LoadState { loading, ready, empty, failed, rateLimited }

/// The relation graph of an AniList franchise (MAL's `AnimeGraphScreen`), built from the titles
/// the watch order walked: pan and zoom, tap a title for its details, long-press it to select
/// it; the layout button switches between "from the selected title" and release order, the
/// others save or share the graph as an image.
class AnilistRelationGraphScreen extends StatefulWidget {
  final int mediaId;
  final String? title;

  /// The user's list entries the caller already read (else read here).
  final AnilistListStatuses? statuses;
  final AnilistRelationsLinks links;

  const AnilistRelationGraphScreen({
    super.key,
    required this.mediaId,
    this.title,
    this.statuses,
    this.links = const AnilistRelationsLinks(),
  });

  @override
  State<AnilistRelationGraphScreen> createState() => _AnilistRelationGraphScreenState();
}

class _AnilistRelationGraphScreenState extends State<AnilistRelationGraphScreen>
    with SingleTickerProviderStateMixin {
  static const double _focusScale = 0.8;

  /// The smallest scale a graph opens at: its labels stay readable.
  static const double _minOpenScale = 0.6;
  static const double _pad = 40;

  /// The share strip stays dark in every theme: the logo asset is drawn on black.
  static const Color _footerColor = Color(0xFF151515);
  static const Color _footerTextColor = Color(0xFFFFFFFF);

  final TransformationController _transform = TransformationController();
  final GlobalKey _captureKey = GlobalKey();
  late final ValueNotifier<int> _selected = ValueNotifier<int>(widget.mediaId);
  late final AnimationController _focusAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 280));
  Animation<Matrix4>? _focusTween;

  AnimeGraphData _data = AnimeGraphData.empty;
  AnilistFranchiseGraph? _graph;
  /// The user's list entries: the node rings follow it without a new layout.
  late final ValueNotifier<AnilistListStatuses> _statuses =
      ValueNotifier(widget.statuses ?? AnilistListStatuses.empty);
  _LoadState _state = _LoadState.loading;
  GraphOrder _order = GraphOrder.fromSelected;

  SugiyamaAlgorithm? _algorithm;
  int _builds = 0;
  Widget? _graphView;
  ColorScheme? _builtForScheme;
  Size _viewport = Size.zero;

  /// The image being made, for sharing or for the gallery; both buttons wait on it.
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _focusAnim.addListener(_onFocusTick);
    _load();
  }

  @override
  void dispose() {
    _focusAnim.dispose();
    _transform.dispose();
    _selected.dispose();
    _statuses.dispose();
    super.dispose();
  }

  /// The node of the opened title: the graph of a franchise walked from another of its titles
  /// is shared, so its root is not always the title the graph was opened from.
  int get _rootNode {
    final graph = _graph;
    if (graph == null) return widget.mediaId;
    return graph.nodes.containsKey(widget.mediaId) ? widget.mediaId : graph.rootId;
  }

  ListEntryView? _statusOfNode(int id) {
    final entry = _graph?.nodes[id];
    return entry == null ? null : _statuses.value.of(entry);
  }

  Future<void> _load({bool force = false}) async {
    final service = widget.links.service;
    final cached = force ? null : service.peek(widget.mediaId);
    if (cached != null) {
      _show(cached);
      return;
    }
    setState(() => _state = _LoadState.loading);
    try {
      final graph = await service.load(widget.mediaId, force: force);
      if (!mounted) return;
      if (graph == null) {
        setState(() => _state = _LoadState.empty);
      } else {
        _show(graph);
      }
    } on AnilistRelationsRateLimited {
      if (mounted) setState(() => _state = _LoadState.rateLimited);
    } catch (_) {
      if (mounted) setState(() => _state = _LoadState.failed);
    }
  }

  void _show(AnilistFranchiseGraph graph) {
    final data = anilistGraphData(graph,
        rootId: graph.nodes.containsKey(widget.mediaId) ? widget.mediaId : graph.rootId);
    setState(() {
      _graph = graph;
      _data = data;
      _state = data.isEmpty ? _LoadState.empty : _LoadState.ready;
      _graphView = null;
    });
    _selected.value = _rootNode;
    if (!data.isEmpty) _focusAfterLayout(animate: false);
    if (widget.statuses == null) {
      unawaited(widget.links.statuses(graph.kinds).then((lists) {
        // Only the rings repaint: no new layout, the view stays where the user moved it.
        if (mounted) _statuses.value = lists;
      }));
    }
  }

  // ---------------------------------------------------------------- graph

  static Color _edgeColor(
          GraphRelation relation, ColorScheme scheme, AppColors colors) =>
      switch (relation) {
        GraphRelation.sequel => colors.success.color,
        GraphRelation.prequel => colors.danger.color,
        _ => scheme.primary,
      };

  /// Builds the graph and its view once; later frames reuse the same widget instance, so a
  /// selection or a status change never re-runs the layout.
  Widget _buildGraphView(ColorScheme scheme, AppColors colors) {
    // Every node is the end of an edge (anilistGraphData keeps only the titles reached).
    final graph = Graph()..isTree = false;
    for (final edge in _data.orderedEdges(_order)) {
      final long = edge.relation == GraphRelation.sequel ||
          edge.relation == GraphRelation.prequel;
      graph.addEdge(
        Node.Id(edge.source),
        Node.Id(edge.target),
        paint: Paint()
          ..color = _edgeColor(edge.relation, scheme, colors)
          ..strokeWidth = long ? 3 : 2
          ..style = PaintingStyle.stroke,
      );
    }
    final algorithm = SugiyamaAlgorithm(SugiyamaConfiguration()
      ..bendPointShape = CurvedBendPointShape(curveLength: 120)
      ..nodeSeparation = 40
      ..levelSeparation = 90);
    _algorithm = algorithm;
    _builtForScheme = scheme;
    return GraphView(
      // A new graph needs a new view: a reused one keeps the nodes where the previous
      // order placed them while the edges follow the new one.
      key: ValueKey(Object.hash(_order, ++_builds)),
      graph: graph,
      algorithm: algorithm,
      animated: false,
      builder: (node) {
        final id = node.key?.value as int;
        final data = _data.nodes[id];
        if (data == null) return const SizedBox.shrink();
        return AnilistGraphNode(
          node: data,
          selectedId: _selected,
          statusChanges: _statuses,
          statusOf: () => _statusOfNode(id),
          onTap: () => _showNodeSheet(data),
          onLongPress: () => _select(id),
        );
      },
    );
  }

  Offset? _centerOf(int id) {
    final algorithm = _algorithm;
    if (algorithm == null) return null;
    for (final node in algorithm.nodeData.keys) {
      if (node.key?.value == id) {
        return node.position +
            Offset(kAnilistGraphNodeSize.width / 2 + _pad,
                kAnilistGraphNodeSize.height / 2 + _pad);
      }
    }
    return null;
  }

  /// Frames the graph once the layout of the current frame exists ([_openView]).
  void _focusAfterLayout({required bool animate}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final view = _openView();
      if (view == null) {
        _focusSelected(animate: animate);
      } else {
        _moveTo(view, animate: animate);
      }
    });
  }

  /// The laid out graph with its padding, in the viewer's child coordinates.
  Rect? _graphBounds() {
    final algorithm = _algorithm;
    if (algorithm == null) return null;
    Rect? bounds;
    for (final MapEntry(key: node, value: data) in algorithm.nodeData.entries) {
      if (data.isDummy) continue; // a bend of a long edge, inside the bounds of its ends
      final r = node.position & kAnilistGraphNodeSize;
      bounds = bounds == null ? r : bounds.expandToInclude(r);
    }
    if (bounds == null) return null;
    return Rect.fromLTRB(bounds.left, bounds.top, bounds.right + 2 * _pad,
        bounds.bottom + 2 * _pad);
  }

  /// The view a graph opens on: the whole graph when it fits at a readable scale (at most
  /// MAL's focus scale, at least [_minOpenScale]), else the selected title at that scale
  /// with the graph's edges kept at the screen's edges, so no side of the screen is empty
  /// while the graph goes on past the other.
  Matrix4? _openView() {
    final bounds = _graphBounds();
    final center = _centerOf(_selected.value) ?? _centerOf(_rootNode);
    if (bounds == null || center == null || _viewport.isEmpty) return null;
    final fit = [
      _focusScale,
      _viewport.width / bounds.width,
      _viewport.height / bounds.height,
    ].reduce((a, b) => a < b ? a : b);
    final scale = fit.clamp(_minOpenScale, _focusScale).toDouble();
    double axis(double view, double lo, double hi, double focus) {
      final size = (hi - lo) * scale;
      if (size <= view) return (view - size) / 2 - lo * scale;
      return (view / 2 - focus * scale).clamp(view - hi * scale, -lo * scale).toDouble();
    }

    return Matrix4.translationValues(
        axis(_viewport.width, bounds.left, bounds.right, center.dx),
        axis(_viewport.height, bounds.top, bounds.bottom, center.dy),
        0)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  void _focusSelected({required bool animate}) {
    final center = _centerOf(_selected.value) ?? _centerOf(_rootNode);
    if (center == null || _viewport.isEmpty) return;
    final target = Matrix4.translationValues(
        _viewport.width / 2 - center.dx * _focusScale,
        _viewport.height / 2 - center.dy * _focusScale,
        0)
      ..scaleByDouble(_focusScale, _focusScale, 1, 1);
    _moveTo(target, animate: animate);
  }

  void _moveTo(Matrix4 target, {required bool animate}) {
    if (!animate) {
      _focusAnim.stop();
      _focusTween = null;
      _transform.value = target;
      return;
    }
    _focusTween = Matrix4Tween(begin: _transform.value, end: target).animate(
        CurvedAnimation(
            parent: _focusAnim, curve: const Cubic(0.23, 1, 0.32, 1)));
    _focusAnim.forward(from: 0);
  }

  void _onFocusTick() {
    final tween = _focusTween;
    if (tween != null) _transform.value = tween.value;
  }

  void _select(int id) {
    if (_selected.value == id) return;
    _selected.value = id;
    _focusSelected(animate: true);
  }

  void _changeOrder(GraphOrder order) {
    if (order == _order) return;
    setState(() {
      _order = order;
      _graphView = null;
    });
    _focusAfterLayout(animate: false);
  }

  // ---------------------------------------------------------------- sheets

  void _showNodeSheet(GraphNodeData node) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => _NodeSheet(
        node: node,
        isSelected: _selected.value == node.id,
        isCurrent: node.id == _rootNode,
        status: _statusOfNode(node.id),
        onSelect: () {
          Navigator.pop(sheetContext);
          _select(node.id);
        },
        onOpen: () {
          Navigator.pop(sheetContext);
          final entry = _graph?.nodes[node.id];
          if (node.id == _rootNode) {
            Navigator.pop(context);
          } else if (entry != null) {
            widget.links.open(context, entry);
          }
        },
      ),
    );
  }

  void _showLegend() {
    final scheme = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(S.current.Rg_Legend,
                style: Theme.of(sheetContext).textTheme.titleLarge),
            const SizedBox(height: 16),
            _LegendRow(
                color: colors.success.color, label: S.current.Rg_Legend_Sequel),
            _LegendRow(
                color: colors.danger.color, label: S.current.Rg_Legend_Prequel),
            _LegendRow(color: scheme.primary, label: S.current.Rg_Legend_Other),
            const SizedBox(height: 12),
            Text(
              S.current.Rg_Legend_Hint,
              style: Theme.of(sheetContext)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _share() => _exportImage(save: false);

  Future<void> _save() => _exportImage(save: true);

  /// Captures the branded graph, then opens the share sheet or, with [save], puts it in the
  /// phone's gallery.
  Future<void> _exportImage({required bool save}) async {
    if (_sharing) return;
    final boundary = _captureKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return;
    setState(() => _sharing = true);
    final stem = safeFileStem('${widget.title ?? 'anilist_graph'}_${widget.mediaId}');
    final png = await captureGraphPng(
      boundary: boundary,
      background: Theme.of(context).scaffoldBackgroundColor,
      footerColor: _footerColor,
      footerTextColor: _footerTextColor,
      brand: S.current.Rg_Brand,
      logoAsset: 'assets/images/mwl-black-bg.png',
    );
    var ok = png != null;
    if (png != null) {
      ok = save
          ? await GallerySaver.savePng(
              png, graphGalleryName(stem, DateTime.now()))
          : await shareGraphPng(png, stem);
    }
    if (!mounted) return;
    setState(() => _sharing = false);
    if (save) {
      showToast(ok ? S.current.Rg_Saved : S.current.Rg_Save_Failed);
    } else if (!ok) {
      showToast(S.current.Rg_Share_Failed);
    }
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final ready = _state == _LoadState.ready;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(S.current.Rg_Graph),
            if (ready)
              Text(
                S.current.Rg_Titles(_data.nodes.length),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
          ],
        ),
        actions: [
          if (ready) ...[
            SelectButton<GraphOrder>(
              icon: Icons.account_tree_outlined,
              title: S.current.Rg_Order,
              selected: _order,
              options: [
                SelectOption(
                    GraphOrder.fromSelected, S.current.Rg_Order_From_Selected,
                    icon: Icons.my_location),
                SelectOption(GraphOrder.bySequel, S.current.Rg_Order_By_Sequel,
                    icon: Icons.timeline),
              ],
              onChanged: _changeOrder,
            ),
            IconButton(
              tooltip: S.current.Rg_Legend,
              onPressed: _showLegend,
              icon: const Icon(Icons.info_outline),
            ),
            IconButton(
              tooltip: S.current.Rg_Save,
              onPressed: _sharing ? null : _save,
              icon: const Icon(Icons.download_outlined),
            ),
            IconButton(
              tooltip: S.current.Rg_Share,
              onPressed: _sharing ? null : _share,
              icon: _sharing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.ios_share),
            ),
          ],
        ],
      ),
      body: switch (_state) {
        _LoadState.loading => _Message(
            loading: true,
            text: S.current.Rg_Loading,
            progress: widget.links.service.progressOf(widget.mediaId),
          ),
        _LoadState.empty =>
          _Message(icon: Icons.hub_outlined, text: S.current.Rg_Unavailable),
        _LoadState.failed => _Message(
            icon: Icons.cloud_off_outlined,
            text: S.current.Rg_Unavailable_Offline,
            onRetry: () => _load(force: true),
          ),
        _LoadState.rateLimited => _Message(
            icon: Icons.hourglass_empty,
            text: S.current.Alr_Rate_Limited_Root,
            onRetry: () => _load(force: true),
          ),
        _LoadState.ready => _graphBody(context),
      },
      floatingActionButton: ready
          ? FloatingActionButton.small(
              tooltip: S.current.Rg_Locate,
              onPressed: () {
                _selected.value = _rootNode;
                _focusSelected(animate: true);
              },
              child: const Icon(Icons.my_location),
            )
          : null,
    );
  }

  Widget _graphBody(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_graphView == null || _builtForScheme != scheme) {
      _graphView = _buildGraphView(scheme, AppColors.of(context));
      _focusAfterLayout(animate: false);
    }
    final graph = LayoutBuilder(
      builder: (context, constraints) {
        _viewport = constraints.biggest;
        return InteractiveViewer(
          constrained: false,
          boundaryMargin: const EdgeInsets.all(double.infinity),
          minScale: 0.05,
          maxScale: 3,
          transformationController: _transform,
          child: RepaintBoundary(
            key: _captureKey,
            child:
                Padding(padding: const EdgeInsets.all(_pad), child: _graphView),
          ),
        );
      },
    );
    if (_data.complete) return graph;
    return Column(
      children: [
        _PartialNotice(
          text: _data.rateLimited
              ? S.current.Alr_Rate_Limited
              : (_graph?.failed ?? false)
                  ? S.current.Alft_Partial_Failed
                  : S.current.Alft_Bounded(_data.nodes.length),
          onRetry: _data.rateLimited || (_graph?.failed ?? false) ? () => _load(force: true) : null,
        ),
        Expanded(child: graph),
      ],
    );
  }
}

/// A strip above a graph that was cut short, with Retry when waiting may help.
class _PartialNotice extends StatelessWidget {
  final String text;
  final VoidCallback? onRetry;

  const _PartialNotice({required this.text, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final warning = AppColors.of(context).warning;
    return Material(
      color: warning.container,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 20, color: warning.onContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: warning.onContainer)),
              ),
              if (onRetry != null)
                TextButton(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                      foregroundColor: warning.onContainer),
                  child: Text(S.current.Rg_Retry),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData? icon;
  final bool loading;
  final String text;
  final VoidCallback? onRetry;

  /// Titles found so far, shown under the spinner while the graph grows.
  final ValueListenable<int>? progress;

  const _Message(
      {this.icon,
      this.loading = false,
      required this.text,
      this.onRetry,
      this.progress});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2.5))
            else
              Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(text,
                textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
            if (progress != null)
              ValueListenableBuilder<int>(
                valueListenable: progress!,
                builder: (context, count, _) => count == 0
                    ? const SizedBox(height: 24)
                    : Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          S.current.Rg_Titles(count),
                          style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
              ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              FilledButton.tonal(
                  onPressed: onRetry, child: Text(S.current.Rg_Retry)),
            ],
          ],
        ),
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendRow({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 16),
          Expanded(child: Text(label)),
        ],
      ),
    );
  }
}

class _NodeSheet extends StatelessWidget {
  final GraphNodeData node;
  final bool isSelected;
  final bool isCurrent;
  final ListEntryView? status;
  final VoidCallback onSelect;
  final VoidCallback onOpen;

  const _NodeSheet({
    required this.node,
    required this.isSelected,
    required this.isCurrent,
    required this.status,
    required this.onSelect,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final listed = status?.status;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppImage(
                url: node.imageUrl,
                width: 72,
                height: 104,
                borderRadius: BorderRadius.circular(8),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(node.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Text(
                      anilistGraphNodeSummary(node),
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (node.mean != null)
                          _Pill(
                              icon: Icons.star_rounded,
                              label: node.mean!.toStringAsFixed(2),
                              color: AppColors.of(context).score.color),
                        _Pill(
                          icon: listed == null
                              ? Icons.add_circle_outline
                              : Icons.bookmark,
                          label: listed?.label(isAnime: true) ?? S.current.Rg_Not_Listed,
                          color: anilistStatusColor(context, status),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: isSelected ? null : onSelect,
                  icon: const Icon(Icons.my_location, size: 18),
                  label: Text(
                      isSelected ? S.current.Rg_Selected : S.current.Rg_Select),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: onOpen,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(S.current.Rg_Open),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;

  const _Pill({required this.icon, required this.label, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = color ?? theme.colorScheme.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: tint),
            const SizedBox(width: 4),
            Text(label, style: theme.textTheme.labelMedium),
          ],
        ),
      ),
    );
  }
}
