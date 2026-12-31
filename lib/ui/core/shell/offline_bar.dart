import 'package:flutter/material.dart';
import 'package:mywatchlist/data/services/connectivity_monitor.dart';
import 'package:mywatchlist/generated/l10n.dart';

/// Subtle top banner displayed globally when [ConnectivityMonitor.isOffline]
/// is true. Uses [ListenableBuilder] so online transitions never rebuild the
/// surrounding shell body.
class OfflineBar extends StatelessWidget {
  const OfflineBar({super.key, this.monitor});

  final ConnectivityMonitor? monitor;

  @override
  Widget build(BuildContext context) {
    final resolved = monitor ?? ConnectivityMonitor.instance;
    return ListenableBuilder(
      listenable: resolved,
      builder: (context, _) {
        final offline = resolved.isOffline;
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        return AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: offline
              ? Material(
                  color: scheme.surfaceContainerHighest,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 15,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              S.current.Ash_Offline_Banner,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity, height: 0),
        );
      },
    );
  }
}
