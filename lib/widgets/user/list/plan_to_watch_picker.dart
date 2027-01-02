import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart' show mediaLine;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Filters Plan to Watch / Plan to Read entries down to released or currently
/// airing titles, excluding not-yet-aired / not-yet-published items.
List<ListEntryView> pickablePlanEntries(Iterable<ListEntryView> entries) => [
      for (final e in entries)
        if (e.releaseState != ReleaseState.notYetReleased) e,
    ];

/// Compact pill banner shown at the top of My List Plan to Watch / Plan to Read
/// tabs, with the stacked covers inside a slightly brighter pill on the right.
class PlanToWatchBanner extends StatelessWidget {
  final List<ListEntryView> entries;
  final bool isAnime;
  final VoidCallback onTap;

  const PlanToWatchBanner({
    super.key,
    required this.entries,
    required this.isAnime,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final thumbs = pickablePlanEntries(entries)
        .where((e) => (e.imageUrl ?? e.largeImageUrl ?? '').isNotEmpty)
        .take(3)
        .toList();
    final border = BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45));
    final innerPillColor = Color.alphaBlend(
      scheme.onSurface.withValues(alpha: 0.08),
      scheme.surfaceContainerHighest,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Material(
        color: scheme.surfaceContainer,
        shape: StadiumBorder(side: border),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 7, 6),
            child: Row(
              children: [
                Icon(Icons.casino_outlined, size: 19, color: scheme.onSurface),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isAnime ? S.current.Ptw_Pick_Watch : S.current.Ptw_Pick_Read,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (thumbs.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: innerPillColor,
                      shape: const StadiumBorder(),
                    ),
                    child: _ThumbStack(entries: thumbs),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ThumbStack extends StatelessWidget {
  final List<ListEntryView> entries;

  const _ThumbStack({required this.entries});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const w = 22.0;
    const h = 30.0;
    const step = 12.0;
    final count = entries.length;
    final stackWidth = w + (count - 1) * step;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: SizedBox(
        width: stackWidth,
        height: h,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            for (var i = 0; i < count; i++)
              Positioned(
                left: i * step,
                child: Transform.rotate(
                  angle: (i - (count - 1) / 2) * 0.09,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      width: w,
                      height: h,
                      color: scheme.surfaceContainerHighest,
                      child: AppImage(
                        url: entries[i].imageUrl ?? entries[i].largeImageUrl,
                        width: w,
                        height: h,
                        fit: BoxFit.contain,
                        placeholderColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Opens the fixed-size "Pick for me" random carousel bottom sheet.
/// Automatically starts a consistent rightward roll as soon as the sheet opens.
Future<void> showPickForMeSheet(
  BuildContext context, {
  required List<ListEntryView> entries,
  required bool isAnime,
  required void Function(ListEntryView entry) onOpen,
  int? displayTotal,
  math.Random? random,
}) async {
  final eligible = pickablePlanEntries(entries);
  if (eligible.isEmpty) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _PickForMeSheet(
      entries: eligible,
      displayTotal: displayTotal ?? entries.length,
      isAnime: isAnime,
      onOpen: (entry) {
        Navigator.of(ctx).pop();
        onOpen(entry);
      },
      random: random ?? math.Random(),
    ),
  );
}

class _PickForMeSheet extends StatefulWidget {
  final List<ListEntryView> entries;
  final int displayTotal;
  final bool isAnime;
  final void Function(ListEntryView entry) onOpen;
  final math.Random random;

  const _PickForMeSheet({
    required this.entries,
    required this.displayTotal,
    required this.isAnime,
    required this.onOpen,
    required this.random,
  });

  @override
  State<_PickForMeSheet> createState() => _PickForMeSheetState();
}

class _PickForMeSheetState extends State<_PickForMeSheet> {
  static const int _rollSteps = 22;
  static const Duration _rollDuration = Duration(milliseconds: 2500);
  static const Curve _rollCurve = Curves.easeOutCubic;
  static const double _sheetBodyHeight = 532.0;

  static final Set<String> _precachedUrls = {};

  late final PageController _pageController;
  final List<ListEntryView> _reel = [];
  int _currentIndex = 0;
  int _rollStartIndex = 0;
  double _rollProgress = 0.0;
  bool _rolling = false;
  bool _precacheStarted = false;

  @override
  void initState() {
    super.initState();
    // Seed initial carousel around a random entry.
    final start = widget.entries[widget.random.nextInt(widget.entries.length)];
    _reel.add(start);
    _reel.add(_randomEntry(excludeId: start.id));
    _pageController = PageController(
      initialPage: 0,
      viewportFraction: 0.46,
    )..addListener(_onPageScroll);
    if (widget.entries.length > 1) {
      _rolling = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_startInitialRoll());
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _precacheAllCovers();
      });
    }
  }

  @override
  void dispose() {
    _pageController.removeListener(_onPageScroll);
    _pageController.dispose();
    super.dispose();
  }

  void _onPageScroll() {
    if (!_rolling || !_pageController.hasClients) return;
    final page = _pageController.page;
    if (page == null) return;
    final progress = ((page - _rollStartIndex) / _rollSteps).clamp(0.0, 1.0);
    if ((progress - _rollProgress).abs() >= 0.01) {
      setState(() => _rollProgress = progress);
    }
  }

  Future<void> _precacheUrl(String? rawUrl) async {
    final url = rawUrl?.trim();
    if (url == null || url.isEmpty || !mounted) return;
    if (!_precachedUrls.add(url)) return;
    try {
      await precacheImage(
        CachedNetworkImageProvider(url),
        context,
        onError: (_, __) {},
      );
    } catch (_) {
      // Non-fatal: widget still renders with placeholder on offline/error.
    }
  }

  void _precacheAllCovers() {
    if (_precacheStarted || !mounted) return;
    _precacheStarted = true;
    for (final entry in widget.entries) {
      unawaited(_precacheUrl(entry.largeImageUrl ?? entry.imageUrl));
    }
  }

  Future<void> _startInitialRoll() async {
    final targetIndex = _currentIndex + _rollSteps;
    final winner = _randomEntry(excludeIds: {_reel[_currentIndex].id});
    _populateRollReel(targetIndex: targetIndex, winner: winner);

    // Warm up the first roll's visible covers right away, and kick off caching
    // the rest of the list in the background for subsequent rolls.
    final initialWarmup = <Future<void>>[
      for (var i = _currentIndex; i <= targetIndex + 1 && i < _reel.length; i++)
        _precacheUrl(_reel[i].largeImageUrl ?? _reel[i].imageUrl),
    ];
    _precacheAllCovers();
    if (initialWarmup.isNotEmpty) {
      await Future.any<void>([
        Future.wait(initialWarmup),
        Future<void>.delayed(const Duration(milliseconds: 180)),
      ]);
    }
    if (!mounted) return;
    await _animateRollTo(targetIndex);
  }

  ListEntryView _randomEntry({int? excludeId, Set<int> excludeIds = const {}}) {
    if (widget.entries.length <= 1) return widget.entries.first;
    final excluded = {
      if (excludeId != null) excludeId,
      ...excludeIds,
    };
    final pool = [
      for (final e in widget.entries)
        if (!excluded.contains(e.id)) e,
    ];
    if (pool.isNotEmpty) {
      return pool[widget.random.nextInt(pool.length)];
    }
    // Fall back to excluding only the most recent id when list has only 2 entries.
    if (excludeId != null) {
      final fallback = widget.entries.where((e) => e.id != excludeId).toList();
      if (fallback.isNotEmpty) {
        return fallback[widget.random.nextInt(fallback.length)];
      }
    }
    return widget.entries[widget.random.nextInt(widget.entries.length)];
  }

  /// Populates [_reel] through `targetIndex + 1` so [winner] lands at
  /// [targetIndex] and never shares a cover with its immediate left or right
  /// visible neighbors.
  void _populateRollReel({
    required int targetIndex,
    required ListEntryView winner,
  }) {
    while (_reel.length < targetIndex - 1) {
      final prevId = _reel.isNotEmpty ? _reel.last.id : null;
      _reel.add(_randomEntry(excludeId: prevId));
    }

    // Left neighbor of winner (targetIndex - 1): avoid both previous item and winner.
    final leftExclude = <int>{
      winner.id,
      if (targetIndex - 2 >= 0 && targetIndex - 2 < _reel.length)
        _reel[targetIndex - 2].id,
    };
    final leftNeighbor = _randomEntry(
      excludeId: winner.id,
      excludeIds: leftExclude,
    );
    if (_reel.length == targetIndex - 1) {
      _reel.add(leftNeighbor);
    } else if (_reel[targetIndex - 1].id == winner.id) {
      _reel[targetIndex - 1] = leftNeighbor;
    }

    // Winner at targetIndex.
    if (_reel.length == targetIndex) {
      _reel.add(winner);
    } else {
      _reel[targetIndex] = winner;
    }

    // Right neighbor of winner (targetIndex + 1): avoid both winner and left neighbor.
    final rightExclude = <int>{
      winner.id,
      _reel[targetIndex - 1].id,
    };
    final rightNeighbor = _randomEntry(
      excludeId: winner.id,
      excludeIds: rightExclude,
    );
    if (_reel.length == targetIndex + 1) {
      _reel.add(rightNeighbor);
    } else {
      _reel[targetIndex + 1] = rightNeighbor;
    }
  }

  /// Always appends exactly [_rollSteps] items to the right so every roll has
  /// identical direction (rightward), travel distance, speed, and duration.
  Future<void> _rollRight() async {
    if (widget.entries.length <= 1) return;
    final current = _reel[_currentIndex];
    final targetIndex = _currentIndex + _rollSteps;
    final winner = _randomEntry(excludeIds: {current.id});
    _populateRollReel(targetIndex: targetIndex, winner: winner);
    await _animateRollTo(targetIndex);
  }

  Future<void> _animateRollTo(int targetIndex) async {
    if (mounted) {
      setState(() {
        _rollStartIndex = _currentIndex;
        _rollProgress = 0.0;
        _rolling = true;
      });
    }
    try {
      await _pageController.animateToPage(
        targetIndex,
        duration: _rollDuration,
        curve: _rollCurve,
      );
    } catch (_) {
      // Sheet disposed mid-animation.
    }
    if (!mounted) return;
    setState(() {
      _currentIndex = targetIndex;
      _rollProgress = 1.0;
      _rolling = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entry = _reel[_currentIndex.clamp(0, _reel.length - 1)];
    final subtitle = _rolling
        ? (widget.isAnime ? S.current.Ptw_Rolling_Watch : S.current.Ptw_Rolling_Read)
        : (widget.isAnime ? S.current.Ptw_Picked_Watch : S.current.Ptw_Picked_Read);
    final info = mediaLine(entry);
    final total = math.max(widget.entries.length, widget.displayTotal);
    final rolledCount = (1 + (_rollProgress * math.max(0, total - 1)).round())
        .clamp(1, math.max(1, total));

    return Container(
      height: _sheetBodyHeight + MediaQuery.paddingOf(context).bottom,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        0,
        20,
        0,
        18 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        S.current.Ptw_Pick_For_Me,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Material(
                  color: scheme.surfaceContainerHigh,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.of(context).pop(),
                    child: const SizedBox(
                      width: 34,
                      height: 34,
                      child: Icon(Icons.close_rounded, size: 18),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 34),
          SizedBox(
            height: 240,
            child: PageView.builder(
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _reel.length,
              onPageChanged: (i) {
                if (mounted) setState(() => _currentIndex = i);
              },
              itemBuilder: (context, index) {
                final item = _reel[index];
                final active = index == _currentIndex;
                return AnimatedScale(
                  scale: active ? 1.0 : 0.90,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: active ? 1.0 : 0.45,
                    duration: const Duration(milliseconds: 200),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _PickCoverCard(
                          url: item.largeImageUrl ?? item.imageUrl,
                          onTap: active && !_rolling
                              ? () => widget.onOpen(item)
                              : null,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 28),
          // Fixed-height slot: minimal progress slider while rolling, title & info when settled.
          SizedBox(
            height: 78,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: _rolling
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 180,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: _rollProgress,
                              minHeight: 4,
                              backgroundColor: scheme.surfaceContainerHighest,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(scheme.primary),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '$rolledCount of $total',
                          maxLines: 1,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          entry.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.18,
                          ),
                        ),
                        if (info.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            info,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _rolling
                ? SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      onPressed: null,
                      style: FilledButton.styleFrom(
                        shape: const StadiumBorder(),
                      ),
                      child: Text(
                        S.current.Ptw_Picking,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  )
                : Row(
                    children: [
                      if (widget.entries.length > 1) ...[
                        Expanded(
                          child: SizedBox(
                            height: 46,
                            child: OutlinedButton.icon(
                              onPressed: () => unawaited(_rollRight()),
                              icon: const Icon(Icons.casino_outlined, size: 18),
                              label: Text(
                                S.current.Ptw_Roll_Again,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              style: OutlinedButton.styleFrom(
                                shape: const StadiumBorder(),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: FilledButton(
                            onPressed: () => widget.onOpen(entry),
                            style: FilledButton.styleFrom(
                              backgroundColor: scheme.inverseSurface,
                              foregroundColor: scheme.onInverseSurface,
                              shape: const StadiumBorder(),
                            ),
                            child: Text(
                              S.current.Open,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Cover card for "Pick for me": portrait posters (`width <= height`) size
/// tightly to their natural aspect ratio (`BoxFit.contain`, zero crop, zero
/// filler bars), while landscape/16:9 images (`width > height`) are center-
/// cropped cleanly inside a `2:3` poster frame (`BoxFit.cover`).
class _PickCoverCard extends StatefulWidget {
  final String? url;
  final VoidCallback? onTap;

  const _PickCoverCard({required this.url, this.onTap});

  @override
  State<_PickCoverCard> createState() => _PickCoverCardState();
}

class _PickCoverCardState extends State<_PickCoverCard> {
  static final Map<String, double> _aspectCache = {};

  ImageStream? _stream;
  ImageStreamListener? _listener;
  double? _naturalRatio;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _PickCoverCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _detach();
      _resolve();
    }
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  void _detach() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  void _resolve() {
    final url = widget.url?.trim();
    if (url == null || url.isEmpty) {
      _naturalRatio = null;
      return;
    }
    final cached = _aspectCache[url];
    if (cached != null) {
      _naturalRatio = cached;
      return;
    }
    _naturalRatio = null;
    final provider = CachedNetworkImageProvider(url);
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        final w = info.image.width;
        final h = info.image.height;
        if (w > 0 && h > 0) {
          final ratio = w / h;
          _aspectCache[url] = ratio;
          if (mounted) setState(() => _naturalRatio = ratio);
        }
        stream.removeListener(listener);
      },
      onError: (_, __) {
        stream.removeListener(listener);
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ratio = _naturalRatio;
    final isLandscape = ratio != null && ratio > 1.0;
    final frameRatio = isLandscape
        ? (2 / 3)
        : (ratio != null ? ratio.clamp(0.55, 1.0) : (2 / 3));
    final fit = isLandscape ? BoxFit.cover : BoxFit.contain;

    return AspectRatio(
      aspectRatio: frameRatio,
      child: GestureDetector(
        onTap: widget.onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            color: scheme.surfaceContainerHighest,
            child: AppImage(
              url: widget.url,
              fit: fit,
              placeholderColor: scheme.surfaceContainerHighest,
            ),
          ),
        ),
      ),
    );
  }
}
