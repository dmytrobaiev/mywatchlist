import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart' show mediaLine;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Niro-style (#64) pill banner shown at the top of Plan to Watch / Plan to Read
/// tabs that launches the random title picker sheet.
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

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Material(
        color: scheme.surfaceContainerHigh,
        shape: StadiumBorder(
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
            child: Row(
              children: [
                Icon(Icons.casino_outlined, size: 22, color: scheme.onSurface),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    isAnime ? 'Pick something to watch' : 'Pick something to read',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (thumbs.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  _ThumbStack(entries: thumbs),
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
    const w = 26.0;
    const h = 36.0;
    final count = entries.length;
    final totalW = w + (count - 1) * 14.0 + 8;

    return Container(
      width: totalW,
      height: h + 6,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (var i = 0; i < count; i++)
            Positioned(
              left: i * 14.0,
              child: Transform.rotate(
                angle: (i - (count - 1) / 2) * 0.1,
                child: AppImage(
                  url: entries[i].imageUrl ?? entries[i].largeImageUrl,
                  width: w,
                  height: h,
                  borderRadius: BorderRadius.circular(6),
                  placeholderColor: scheme.surfaceContainerHighest,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens the Niro-style (#65) "Pick for me" random carousel bottom sheet.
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
  late final PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.random.nextInt(widget.entries.length);
    _pageController = PageController(
      initialPage: _currentIndex,
      viewportFraction: 0.56,
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _rollAgain() {
    if (widget.entries.length <= 1) return;
    var next = widget.random.nextInt(widget.entries.length);
    if (next == _currentIndex) {
      next = (_currentIndex + 1) % widget.entries.length;
    }
    setState(() => _currentIndex = next);
    _pageController.animateToPage(
      next,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entry = widget.entries[_currentIndex];
    final subtitle = widget.isAnime
        ? 'Picked from your Plan to Watch'
        : 'Picked from your Plan to Read';
    final info = mediaLine(entry);

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        0,
        18,
        0,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pick for me',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodyMedium?.copyWith(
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
                      width: 38,
                      height: 38,
                      child: Icon(Icons.close_rounded, size: 20),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          SizedBox(
            height: 270,
            child: PageView.builder(
              controller: _pageController,
              itemCount: widget.entries.length,
              onPageChanged: (i) => setState(() => _currentIndex = i),
              itemBuilder: (context, index) {
                final item = widget.entries[index];
                final active = index == _currentIndex;
                return AnimatedScale(
                  scale: active ? 1.0 : 0.86,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: active ? 1.0 : 0.45,
                    duration: const Duration(milliseconds: 220),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: GestureDetector(
                        onTap: active ? () => widget.onOpen(item) : null,
                        child: AppImage(
                          url: item.largeImageUrl ?? item.imageUrl,
                          fit: BoxFit.cover,
                          borderRadius: BorderRadius.circular(18),
                          placeholderColor: scheme.surfaceContainerHighest,
                          semanticLabel: item.title,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              entry.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (info.isNotEmpty) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                info,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
          const SizedBox(height: 22),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: FilledButton.tonalIcon(
                      onPressed: widget.entries.length > 1 ? _rollAgain : null,
                      style: FilledButton.styleFrom(
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.casino_outlined, size: 19),
                      label: const Text('Roll again'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 50,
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
