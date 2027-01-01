import 'package:flutter/material.dart';

/// Centered icon, title, text and an optional button: the empty, error and sign-in states of
/// the AniList profile (MAL's profile message, copied so the AniList app keeps no MAL import).
class AnilistProfileMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;

  const AnilistProfileMessage({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            if (body != null) ...[
              const SizedBox(height: 8),
              Text(
                body!,
                style:
                    theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 20),
              FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// A spinner with an optional caption.
class AnilistProfileLoading extends StatelessWidget {
  final String? label;

  const AnilistProfileLoading({super.key, this.label});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
          if (label != null) ...[
            const SizedBox(height: 14),
            Text(label!, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }
}

/// Pull to refresh of the profile, given to every tab ([AnilistProfileTabScroll]).
class AnilistProfileRefresh extends InheritedWidget {
  final Future<void> Function() onRefresh;

  const AnilistProfileRefresh({super.key, required this.onRefresh, required super.child});

  static Future<void> Function()? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AnilistProfileRefresh>()?.onRefresh;

  @override
  bool updateShouldNotify(AnilistProfileRefresh oldWidget) => oldWidget.onRefresh != onRefresh;
}

/// The scrollable body of one profile tab, under the pinned header of the profile's
/// `NestedScrollView` (MAL's profile tab scroll): the overlap injector first, the
/// [storageKey] keeps the scroll position when the user swipes away and back, and a pull
/// from the top reloads the whole profile.
class AnilistProfileTabScroll extends StatelessWidget {
  final String storageKey;
  final List<Widget> slivers;

  const AnilistProfileTabScroll({super.key, required this.storageKey, required this.slivers});

  @override
  Widget build(BuildContext context) {
    final scroll = CustomScrollView(
      key: PageStorageKey<String>(storageKey),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverOverlapInjector(handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context)),
        ...slivers,
        SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
      ],
    );
    final refresh = AnilistProfileRefresh.of(context);
    if (refresh == null) return scroll;
    return RefreshIndicator(onRefresh: refresh, child: scroll);
  }
}

/// [child] filling the rest of a tab (empty, loading and error states).
Widget anilistTabFill(Widget child) => SliverFillRemaining(hasScrollBody: false, child: child);
