import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart' show mediaLine;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Compact pill banner shown at the top of My List Plan to Watch / Plan to Read
/// tabs, with the stacked posters separated into their own pill beside the
/// trigger pill.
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
    final thumbs = entries
        .where((e) => (e.imageUrl ?? e.largeImageUrl ?? '').isNotEmpty)
        .take(3)
        .toList();
    final border = BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4));

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: Material(
              color: scheme.surfaceContainerHigh,
              shape: StadiumBorder(side: border),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  child: Row(
                    children: [
                      Icon(Icons.casino_outlined, size: 19, color: scheme.onSurface),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isAnime ? 'Pick something to watch' : 'Pick something to read',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (thumbs.isNotEmpty) ...[
            const SizedBox(width: 8),
            Material(
              color: scheme.surfaceContainerHigh,
              shape: StadiumBorder(side: border),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: _ThumbStack(entries: thumbs),
              ),
            ),
          ],
        ],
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
  math.Random? random,
}) async {
  if (entries.isEmpty) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _PickForMeSheet(
      entries: entries,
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
  final bool isAnime;
  final void Function(ListEntryView entry) onOpen;
  final math.Random random;

  const _PickForMeSheet({
    required this.entries,
    required this.isAnime,
    required this.onOpen,
    required this.random,
  });

  @override
  State<_PickForMeSheet> createState() => _PickForMeSheetState();
}

class _PickForMeSheetState extends State<_PickForMeSheet> {
  static const int _rollSteps = 12;
  static const Duration _rollDuration = Duration(milliseconds: 1350);
  static const Curve _rollCurve = Curves.easeOutQuart;
  static const double _sheetBodyHeight = 432.0;

  late final PageController _pageController;
  final List<ListEntryView> _reel = [];
  int _currentIndex = 0;
  bool _rolling = false;

  @override
  void initState() {
    super.initState();
    // Seed initial carousel around a random entry.
    final start = widget.entries[widget.random.nextInt(widget.entries.length)];
    _reel.add(start);
    _reel.add(_randomEntry(excludeId: start.id));
    _pageController = PageController(
      initialPage: 0,
      viewportFraction: 0.52,
    );
    if (widget.entries.length > 1) {
      _rolling = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_rollRight());
      });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  ListEntryView _randomEntry({int? excludeId}) {
    if (widget.entries.length <= 1) return widget.entries.first;
    var candidate = widget.entries[widget.random.nextInt(widget.entries.length)];
    if (excludeId != null && candidate.id == excludeId) {
      final idx = widget.entries.indexWhere((e) => e.id == excludeId);
      candidate = widget.entries[(idx + 1) % widget.entries.length];
    }
    return candidate;
  }

  /// Always appends exactly [_rollSteps] items to the right so every roll has
  /// identical direction (rightward), travel distance, speed, and duration.
  Future<void> _rollRight() async {
    if (widget.entries.length <= 1) return;
    final current = _reel[_currentIndex];
    final targetIndex = _currentIndex + _rollSteps;
    final winner = _randomEntry(excludeId: current.id);

    // Ensure the reel extends past targetIndex + 1 so the right neighbor renders cleanly.
    while (_reel.length <= targetIndex + 1) {
      final prevId = _reel.isNotEmpty ? _reel.last.id : null;
      _reel.add(_randomEntry(excludeId: prevId));
    }
    _reel[targetIndex] = winner;

    if (mounted) {
      setState(() => _rolling = true);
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
      _rolling = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entry = _reel[_currentIndex.clamp(0, _reel.length - 1)];
    final subtitle = widget.isAnime
        ? 'Picked from your Plan to Watch'
        : 'Picked from your Plan to Read';
    final info = mediaLine(entry);

    return Container(
      height: _sheetBodyHeight + MediaQuery.paddingOf(context).bottom,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        0,
        16,
        0,
        16 + MediaQuery.paddingOf(context).bottom,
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
                        'Pick for me',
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
          const SizedBox(height: 14),
          SizedBox(
            height: 224,
            child: AbsorbPointer(
              absorbing: _rolling,
              child: PageView.builder(
                controller: _pageController,
                itemCount: _reel.length,
                onPageChanged: (i) {
                  if (mounted) setState(() => _currentIndex = i);
                },
                itemBuilder: (context, index) {
                  final item = _reel[index];
                  final active = index == _currentIndex;
                  return AnimatedScale(
                    scale: active ? 1.0 : 0.88,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: active ? 1.0 : 0.45,
                      duration: const Duration(milliseconds: 200),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 2 / 3,
                          child: GestureDetector(
                            onTap: active && !_rolling
                                ? () => widget.onOpen(item)
                                : null,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                color: scheme.surfaceContainerHighest,
                                child: AppImage(
                                  url: item.largeImageUrl ?? item.imageUrl,
                                  fit: BoxFit.contain,
                                  placeholderColor:
                                      scheme.surfaceContainerHighest,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Fixed-height title & metadata slot so the sheet size never jumps.
          SizedBox(
            height: 58,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                  if (info.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      info,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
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
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 10),
                          Text(
                            'Picking',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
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
                              label: const Text(
                                'Roll again',
                                style: TextStyle(fontWeight: FontWeight.w600),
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
                            child: const Text(
                              'Open',
                              style: TextStyle(fontWeight: FontWeight.w700),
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
