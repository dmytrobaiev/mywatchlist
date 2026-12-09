import 'package:flutter/material.dart';
import 'package:mywatchlist/services/audio/theme_player_controller.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/themes/theme_player_sheet.dart';
import 'package:mywatchlist/widgets/themes/theme_webview_player.dart';

/// Docked Niro-style (#69) pill mini-player bar shown whenever an AnimeThemes
/// track is active. Tapping opens [showThemePlayerSheet]; play/pause and close
/// act directly on [ThemePlayerController].
class ThemeMiniPlayerBar extends StatelessWidget {
  final ThemePlayerController? controller;
  final EdgeInsetsGeometry margin;

  /// When true, mounts a 1x1 hidden [ThemeWebViewPlayer] so background audio
  /// continues playing when the full player sheet is minimized.
  final bool hostAudioWebView;

  const ThemeMiniPlayerBar({
    super.key,
    this.controller,
    this.margin = const EdgeInsets.fromLTRB(12, 0, 12, 10),
    this.hostAudioWebView = false,
  });

  @override
  Widget build(BuildContext context) {
    final ctrl = controller ?? ThemePlayerController.instance;
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final track = ctrl.current;
        if (track == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final streamUrl = ctrl.activeStreamUrl;

        return Padding(
          padding: margin,
          child: Stack(
            children: [
              if (hostAudioWebView && streamUrl != null)
                SizedBox(
                  width: 1,
                  height: 1,
                  child: Opacity(
                    opacity: 0.01,
                    child: ThemeWebViewPlayer(
                      controller: ctrl,
                      url: streamUrl,
                      isAudio: true,
                      initialPositionSeconds: ctrl.position.inMilliseconds / 1000.0,
                      autoPlay: ctrl.isPlaying,
                    ),
                  ),
                ),
              Material(
                color: scheme.surfaceContainerHigh,
                elevation: 6,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => showThemePlayerSheet(context, controller: ctrl),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                    child: Row(
                      children: [
                        AppImage(
                          url: track.animeCoverUrl,
                          width: 40,
                          height: 40,
                          borderRadius: BorderRadius.circular(10),
                          placeholderColor: scheme.surfaceContainerHighest,
                          errorWidget: (_) => Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.music_note_rounded,
                                size: 20, color: scheme.onSurfaceVariant),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.songTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (track.artistsText.isNotEmpty)
                                Text(
                                  track.artistsText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: ctrl.isPlaying ? 'Pause' : 'Play',
                          icon: Icon(
                            ctrl.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          ),
                          onPressed: ctrl.togglePlayPause,
                        ),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: ctrl.stop,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
