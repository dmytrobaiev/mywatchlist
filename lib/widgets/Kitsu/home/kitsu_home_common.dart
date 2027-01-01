import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_home_service.dart' show KitsuHomeRead;
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart' show KitsuTitleCard;
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

/// Loads one Kitsu home section through its [read] (memory, device, then network): what is
/// kept shows at once ([KitsuHomeRead.peek]), coming back to the home or scrolling back to the
/// section asks nothing until the answer is older than its max age. Otherwise [loading] until
/// the answer, a "Try again" card when it fails (or nothing with [hideOnError]) and [builder]
/// with the data. A new [refresh] value reloads with `force` and keeps the old data on screen
/// until the new answer comes; a new [read] key starts over. Nothing reloads on a rebuild.
class KitsuHomeAsync<T extends Object> extends StatefulWidget {
  final KitsuHomeRead<T> read;
  final int refresh;
  final Widget loading;
  final Widget Function(BuildContext context, T data) builder;

  /// Draws nothing when the read fails (a bonus row).
  final bool hideOnError;

  const KitsuHomeAsync({
    super.key,
    required this.read,
    required this.loading,
    required this.builder,
    this.refresh = 0,
    this.hideOnError = false,
  });

  @override
  State<KitsuHomeAsync<T>> createState() => _KitsuHomeAsyncState<T>();
}

class _KitsuHomeAsyncState<T extends Object> extends State<KitsuHomeAsync<T>> {
  T? _data;
  bool _failed = false;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _start(force: false);
  }

  @override
  void didUpdateWidget(covariant KitsuHomeAsync<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.read.key != widget.read.key) {
      _data = null;
      _failed = false;
      _start(force: false);
    } else if (oldWidget.refresh != widget.refresh) {
      _start(force: true);
    }
  }

  Future<void> _start({required bool force}) async {
    // A load still running is for an older key or request: its answer must not land here.
    final token = ++_token;
    final read = widget.read;
    if (!force) {
      T? kept;
      try {
        kept = read.peek();
      } catch (_) {}
      if (kept != null) {
        _data = kept;
        _failed = false;
        return;
      }
    }
    if (_failed && mounted) setState(() => _failed = false);
    try {
      final data = await read.load(force);
      if (!mounted || token != _token) return;
      setState(() {
        _data = data;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() => _failed = _data == null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data != null) return widget.builder(context, data);
    if (_failed) {
      if (widget.hideOnError) return const SizedBox.shrink();
      return KitsuHomeMessage(
        icon: Icons.cloud_off_outlined,
        text: S.current.Hw_Section_Failed,
        actionLabel: S.current.Hw_Retry,
        onAction: () => unawaited(_start(force: true)),
      );
    }
    return widget.loading;
  }
}

/// A compact state card of a home section (empty, failed) with an optional action, drawn like
/// MyAnimeList's home.
class KitsuHomeMessage extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  const KitsuHomeMessage({super.key, required this.icon, required this.text, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          Icon(icon, size: 40, color: scheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// Title row of a Kitsu home section, drawn like MyAnimeList's home headers: the title and,
/// when [onTap] opens the whole list, the "View all" arrow. The whole row is the tap target.
class KitsuHomeHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onTap;

  const KitsuHomeHeader({super.key, required this.title, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ),
          if (onTap != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: Icon(
                Icons.arrow_forward_rounded,
                size: 22,
                color: theme.colorScheme.onSurfaceVariant,
                semanticLabel: S.current.Hw_View_All,
              ),
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}

/// Header over a body, with MyAnimeList's vertical spacing.
class KitsuHomeBlock extends StatelessWidget {
  final Widget header;
  final Widget body;

  const KitsuHomeBlock({super.key, required this.header, required this.body});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [header, body]),
      );
}

/// Placeholder of a home row while it loads (one shared shimmer).
class KitsuHomeRowSkeleton extends StatelessWidget {
  final double cardWidth;
  final double cardHeight;

  const KitsuHomeRowSkeleton({super.key, required this.cardWidth, required this.cardHeight});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ShimmerColor(
      Container(
        height: cardHeight,
        padding: const EdgeInsets.all(8),
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 6,
          itemExtent: cardWidth + 12,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          itemBuilder: (_, __) => Padding(
            padding: const EdgeInsets.only(top: 4, left: 6, right: 6),
            child: DecoratedBox(
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(KitsuTitleCard.radius)),
            ),
          ),
        ),
      ),
    );
  }
}

/// A fixed-height placeholder of a row of cards that are not title cards (reactions, news).
class KitsuHomeBoxSkeleton extends StatelessWidget {
  final double height;

  const KitsuHomeBoxSkeleton({super.key, required this.height});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ShimmerColor(
      Container(
        height: height,
        margin: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
