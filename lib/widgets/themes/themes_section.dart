import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/AnimeThemes/animethemes_api.dart';
import 'package:mywatchlist/services/api/AnimeThemes/animethemes_models.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart' show ThemeSong;
import 'package:mywatchlist/services/audio/theme_player_controller.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show openLink;
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/themes/artist_themes_page.dart';
import 'package:mywatchlist/widgets/themes/theme_player_sheet.dart';
import 'package:mywatchlist/widgets/themes/theme_webview_player.dart';

/// Niro-style (#24, #25) Opening & Ending Themes section powered by
/// [AnimeThemesApi], with automatic fallback to MAL's text theme songs when
/// AnimeThemes is offline, returns 503, or has no match.
class ThemesSection extends StatefulWidget {
  final int? malId;
  final String animeTitle;
  final String? coverUrl;
  final List<ThemeSong>? fallbackOpenings;
  final List<ThemeSong>? fallbackEndings;
  final AnimeThemesApi? api;
  final ThemePlayerController? controller;
  final EdgeInsetsGeometry padding;

  const ThemesSection({
    super.key,
    required this.malId,
    required this.animeTitle,
    this.coverUrl,
    this.fallbackOpenings,
    this.fallbackEndings,
    this.api,
    this.controller,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  @override
  State<ThemesSection> createState() => _ThemesSectionState();
}

class _ThemesSectionState extends State<ThemesSection> {
  AnimeThemesBundle? _bundle;
  bool _loaded = false;
  int? _expandedTrackId;
  bool _showAllOpenings = false;
  bool _showAllEndings = false;

  ThemePlayerController get _ctrl =>
      widget.controller ?? ThemePlayerController.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant ThemesSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.malId != widget.malId) {
      _bundle = null;
      _loaded = false;
      _expandedTrackId = null;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final malId = widget.malId;
    if (malId == null || malId <= 0) {
      if (mounted) setState(() => _loaded = true);
      return;
    }
    final result = await (widget.api ?? AnimeThemesApi.instance).fetchByMalId(
      malId,
      fallbackTitle: widget.animeTitle,
      fallbackCover: widget.coverUrl,
    );
    if (!mounted) return;
    setState(() {
      _bundle = result;
      _loaded = true;
    });
  }

  List<AnimeThemeTrack> _fallbackTracks(List<ThemeSong>? raw, String type) {
    if (raw == null || raw.isEmpty) return const [];
    return [
      for (var i = 0; i < raw.length; i++)
        AnimeThemeTrack(
          id: -(type == 'OP' ? 1000 : 2000) - i,
          animeTitle: widget.animeTitle,
          animeCoverUrl: widget.coverUrl,
          malId: widget.malId,
          type: type,
          sequence: i + 1,
          slug: '$type${i + 1}',
          songTitle: raw[i].name ?? '',
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final openings = (_bundle != null && _bundle!.openings.isNotEmpty)
        ? _bundle!.openings
        : _fallbackTracks(widget.fallbackOpenings, 'OP');
    final endings = (_bundle != null && _bundle!.endings.isNotEmpty)
        ? _bundle!.endings
        : _fallbackTracks(widget.fallbackEndings, 'ED');

    if (!_loaded && openings.isEmpty && endings.isEmpty) {
      return const SizedBox.shrink();
    }
    if (openings.isEmpty && endings.isEmpty) {
      return const SizedBox.shrink();
    }

    final allQueue = [...openings, ...endings];

    return Padding(
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (openings.isNotEmpty) ...[
            _ThemeGroupCard(
              title: openings.length == 1
                  ? S.current.Opening_Songs
                  : S.current.Opening_Songs,
              tracks: openings,
              allQueue: allQueue,
              expandedTrackId: _expandedTrackId,
              showAll: _showAllOpenings,
              onToggleShowAll: () =>
                  setState(() => _showAllOpenings = !_showAllOpenings),
              onToggleExpand: (id) => setState(
                () => _expandedTrackId = _expandedTrackId == id ? null : id,
              ),
              controller: _ctrl,
            ),
            if (endings.isNotEmpty) const SizedBox(height: 18),
          ],
          if (endings.isNotEmpty)
            _ThemeGroupCard(
              title: S.current.Ending_Songs,
              tracks: endings,
              allQueue: allQueue,
              expandedTrackId: _expandedTrackId,
              showAll: _showAllEndings,
              onToggleShowAll: () =>
                  setState(() => _showAllEndings = !_showAllEndings),
              onToggleExpand: (id) => setState(
                () => _expandedTrackId = _expandedTrackId == id ? null : id,
              ),
              controller: _ctrl,
            ),
        ],
      ),
    );
  }
}

class _ThemeGroupCard extends StatelessWidget {
  static const int _previewMax = 5;

  final String title;
  final List<AnimeThemeTrack> tracks;
  final List<AnimeThemeTrack> allQueue;
  final int? expandedTrackId;
  final bool showAll;
  final VoidCallback onToggleShowAll;
  final ValueChanged<int> onToggleExpand;
  final ThemePlayerController controller;

  const _ThemeGroupCard({
    required this.title,
    required this.tracks,
    required this.allQueue,
    required this.expandedTrackId,
    required this.showAll,
    required this.onToggleShowAll,
    required this.onToggleExpand,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasOverflow = tracks.length > _previewMax;
    final visible = (!showAll && hasOverflow)
        ? tracks.take(_previewMax).toList()
        : tracks;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (hasOverflow)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                onPressed: onToggleShowAll,
                child: Text(showAll ? S.current.Amp_Show_Less : '${S.current.View_All} ›'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(18),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Column(
              children: [
                for (var i = 0; i < visible.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 14,
                      endIndent: 14,
                      color: scheme.outlineVariant.withValues(alpha: 0.25),
                    ),
                  _ThemeRow(
                    track: visible[i],
                    queue: allQueue,
                    expanded: expandedTrackId == visible[i].id,
                    onToggleExpand: () => onToggleExpand(visible[i].id),
                    controller: controller,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ThemeRow extends StatelessWidget {
  final AnimeThemeTrack track;
  final List<AnimeThemeTrack> queue;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final ThemePlayerController controller;

  const _ThemeRow({
    required this.track,
    required this.queue,
    required this.expanded,
    required this.onToggleExpand,
    required this.controller,
  });

  void _openFullPlayer(BuildContext context) {
    if (!track.hasPlayableMedia) {
      openLink(context, track.youtubeMusicSearchUrl);
      return;
    }
    controller.play(track, queue: queue);
    showThemePlayerSheet(context, controller: controller);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final playable = track.hasPlayableMedia;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onToggleExpand,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => _openFullPlayer(context),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AppImage(
                          url: track.animeCoverUrl,
                          width: 48,
                          height: 48,
                          borderRadius: BorderRadius.circular(10),
                          placeholderColor: scheme.surfaceContainerHighest,
                          errorWidget: (_) => Container(
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.music_note_rounded,
                                size: 22, color: scheme.onSurfaceVariant),
                          ),
                        ),
                        Center(
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              size: 17,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.songTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (track.listSubtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          track.listSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Inline WebView video preview (#25)
                if (playable && track.videoUrl != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ThemeWebViewPlayer(
                            controller: controller,
                            url: track.videoUrl!,
                            isAudio: false,
                            autoPlay: true,
                          ),
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: Material(
                              color: Colors.black.withValues(alpha: 0.6),
                              shape: const CircleBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => _openFullPlayer(context),
                                child: const SizedBox(
                                  width: 34,
                                  height: 34,
                                  child: Icon(
                                    Icons.open_in_full_rounded,
                                    size: 17,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                // Artist pills (#25)
                if (track.artists.isNotEmpty) ...[
                  Text(
                    'Artist',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final artist in track.artists)
                        Material(
                          color: scheme.surfaceContainerHighest,
                          shape: const StadiumBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => AppRoutes.push<void>(
                              context,
                              ArtistThemesPage(artist: artist, controller: controller),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(5, 4, 10, 4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ClipOval(
                                    child: AppImage(
                                      url: artist.imageUrl,
                                      width: 24,
                                      height: 24,
                                      fit: BoxFit.cover,
                                      placeholderColor: scheme.surfaceContainerLow,
                                      errorWidget: (_) => Container(
                                        width: 24,
                                        height: 24,
                                        color: scheme.surfaceContainerLow,
                                        child: Icon(Icons.person_rounded,
                                            size: 14, color: scheme.onSurfaceVariant),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    artist.name,
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(Icons.chevron_right_rounded,
                                      size: 16, color: scheme.onSurfaceVariant),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                // Listen on pills (#25)
                Text(
                  'Listen on',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _InlineServicePill(
                        label: 'Spotify',
                        icon: Icons.graphic_eq_rounded,
                        accent: const Color(0xFF1DB954),
                        onTap: () => openLink(context, track.spotifySearchUrl),
                      ),
                      const SizedBox(width: 8),
                      _InlineServicePill(
                        label: 'YouTube Music',
                        icon: Icons.play_circle_filled_rounded,
                        accent: const Color(0xFFFF0000),
                        onTap: () => openLink(context, track.youtubeMusicSearchUrl),
                      ),
                      const SizedBox(width: 8),
                      _InlineServicePill(
                        label: 'Apple Music',
                        icon: Icons.music_note_rounded,
                        accent: const Color(0xFFFA243C),
                        onTap: () => openLink(context, track.appleMusicSearchUrl),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _InlineServicePill extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  const _InlineServicePill({
    required this.label,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: accent),
              const SizedBox(width: 6),
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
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
