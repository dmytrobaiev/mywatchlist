import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/AnimeThemes/animethemes_models.dart';
import 'package:mywatchlist/services/audio/theme_player_controller.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show openLink;
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/themes/artist_themes_page.dart';
import 'package:mywatchlist/widgets/themes/theme_webview_player.dart';

/// Opens the Niro-style (#26, #27, #70) full AnimeThemes player modal sheet.
Future<void> showThemePlayerSheet(
  BuildContext context, {
  ThemePlayerController? controller,
}) {
  final ctrl = controller ?? ThemePlayerController.instance;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => ThemePlayerSheet(controller: ctrl),
  );
}

/// Full theme player sheet supporting Video (`v.animethemes.moe/*.webm`) and
/// Audio (`a.animethemes.moe/*.ogg`) modes via [ThemeWebViewPlayer], ±10s seek,
/// streaming links, clickable Artist cards, and an `Up next` queue (#26, #27, #70).
class ThemePlayerSheet extends StatelessWidget {
  final ThemePlayerController controller;

  const ThemePlayerSheet({super.key, required this.controller});

  static String _fmt(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 35999);
    final m = totalSec ~/ 60;
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final track = controller.current;
        if (track == null) {
          return const SizedBox(
            height: 200,
            child: Center(child: Text('Nothing playing')),
          );
        }
        final isAudio = controller.mode == ThemePlayMode.audio;
        final streamUrl = controller.activeStreamUrl;
        final posMs = controller.position.inMilliseconds.toDouble();
        final durMs = controller.duration.inMilliseconds.toDouble();
        final maxMs = durMs > 0 ? durMs : 1.0;
        final upNext = controller.upNext;

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.92,
          minChildSize: 0.6,
          maxChildSize: 0.96,
          builder: (context, scrollController) => ListView(
            controller: scrollController,
            padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              // 16:9 media stage (WebView video / cover + audio WebView)
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  color: Colors.black,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (streamUrl != null)
                        ThemeWebViewPlayer(
                          controller: controller,
                          url: streamUrl,
                          isAudio: isAudio,
                          initialPositionSeconds: posMs / 1000.0,
                          autoPlay: controller.isPlaying,
                        ),
                      if (isAudio)
                        AppImage(
                          url: track.animeCoverUrl,
                          fit: BoxFit.cover,
                          placeholderColor: scheme.surfaceContainerHighest,
                        ),
                      // Playback transport overlay (-10s, Play/Pause, +10s)
                      Container(
                        color: Colors.black.withValues(alpha: isAudio ? 0.35 : 0.18),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _OverlayTransportButton(
                              icon: Icons.replay_10_rounded,
                              onTap: () => controller.seekRelative(
                                const Duration(seconds: -10),
                              ),
                            ),
                            const SizedBox(width: 20),
                            _OverlayTransportButton(
                              icon: controller.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 56,
                              iconSize: 32,
                              loading: controller.isLoading,
                              onTap: controller.togglePlayPause,
                            ),
                            const SizedBox(width: 20),
                            _OverlayTransportButton(
                              icon: Icons.forward_10_rounded,
                              onTap: () => controller.seekRelative(
                                const Duration(seconds: 10),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Progress slider + timestamps
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Column(
                  children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                      ),
                      child: Slider(
                        value: posMs.clamp(0.0, maxMs),
                        max: maxMs,
                        onChanged: (v) => controller.seekTo(
                          Duration(milliseconds: v.round()),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _fmt(controller.position),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          _fmt(controller.duration),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Song title, artists, anime + OP/ED + episodes
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.songTitle,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (track.artistsText.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        track.artistsText,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      track.playerMetaLine,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (controller.error != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        controller.error!,
                        style: theme.textTheme.labelSmall?.copyWith(color: scheme.error),
                      ),
                    ],
                    const SizedBox(height: 16),
                    // Video / Audio segmented pills (#26, #70)
                    Row(
                      children: [
                        _ModePill(
                          icon: Icons.videocam_outlined,
                          label: 'Video',
                          selected: !isAudio,
                          enabled: track.videoUrl != null,
                          onTap: () => controller.setMode(ThemePlayMode.video),
                        ),
                        const SizedBox(width: 10),
                        _ModePill(
                          icon: Icons.headphones_rounded,
                          label: 'Audio',
                          selected: isAudio,
                          enabled: track.audioUrl != null || track.videoUrl != null,
                          onTap: () => controller.setMode(ThemePlayMode.audio),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Videos and audio from AnimeThemes',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
                      ),
                    ),
                    const SizedBox(height: 20),
                    // Listen on
                    Text(
                      'Listen on',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _ListenOnChip(
                            label: 'Spotify',
                            icon: Icons.graphic_eq_rounded,
                            accent: const Color(0xFF1DB954),
                            onTap: () => openLink(context, track.spotifySearchUrl),
                          ),
                          const SizedBox(width: 8),
                          _ListenOnChip(
                            label: 'YouTube Music',
                            icon: Icons.play_circle_filled_rounded,
                            accent: const Color(0xFFFF0000),
                            onTap: () => openLink(context, track.youtubeMusicSearchUrl),
                          ),
                          const SizedBox(width: 8),
                          _ListenOnChip(
                            label: 'Apple Music',
                            icon: Icons.music_note_rounded,
                            accent: const Color(0xFFFA243C),
                            onTap: () => openLink(context, track.appleMusicSearchUrl),
                          ),
                        ],
                      ),
                    ),
                    // Artists
                    if (track.artists.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      Text(
                        'Artist',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      for (final artist in track.artists)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Material(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(16),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => AppRoutes.push<void>(
                                context,
                                ArtistThemesPage(artist: artist, controller: controller),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    ClipOval(
                                      child: AppImage(
                                        url: artist.imageUrl,
                                        width: 48,
                                        height: 48,
                                        fit: BoxFit.cover,
                                        placeholderColor: scheme.surfaceContainerHighest,
                                        errorWidget: (_) => Container(
                                          width: 48,
                                          height: 48,
                                          color: scheme.surfaceContainerHighest,
                                          child: Icon(Icons.person_rounded,
                                              color: scheme.onSurfaceVariant),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        artist.name,
                                        style: theme.textTheme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Icon(Icons.chevron_right_rounded,
                                        color: scheme.onSurfaceVariant),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                    // Up next (#27)
                    if (upNext.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text(
                        'Up next',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      for (final item in upNext)
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => controller.play(item, mode: controller.mode),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                AppImage(
                                  url: item.animeCoverUrl,
                                  width: 46,
                                  height: 46,
                                  borderRadius: BorderRadius.circular(10),
                                  placeholderColor: scheme.surfaceContainerHighest,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.songTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        item.listSubtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(Icons.play_arrow_rounded, color: scheme.onSurface),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OverlayTransportButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final double iconSize;
  final bool loading;

  const _OverlayTransportButton({
    required this.icon,
    required this.onTap,
    this.size = 44,
    this.iconSize = 24,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.45),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                  )
                : Icon(icon, size: iconSize, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _ModePill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = selected ? scheme.inverseSurface : scheme.surfaceContainerHigh;
    final fg = selected
        ? scheme.onInverseSurface
        : (enabled ? scheme.onSurface : scheme.onSurfaceVariant.withValues(alpha: 0.5));
    return Material(
      color: bg,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 7),
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ListenOnChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  const _ListenOnChip({
    required this.label,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: accent),
              const SizedBox(width: 7),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
