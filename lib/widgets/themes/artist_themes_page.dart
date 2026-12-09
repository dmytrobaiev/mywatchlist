import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/AnimeThemes/animethemes_api.dart';
import 'package:mywatchlist/services/api/AnimeThemes/animethemes_models.dart';
import 'package:mywatchlist/services/audio/theme_player_controller.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show openLink;
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/themes/theme_mini_player_bar.dart';
import 'package:mywatchlist/widgets/themes/theme_player_sheet.dart';
import 'package:share_plus/share_plus.dart';

/// Niro-style (#69) AnimeThemes artist detail page: circular avatar, artist
/// name, theme count, external links chips, full anime themes list, and docked
/// mini-player bar.
class ArtistThemesPage extends StatefulWidget {
  final AnimeThemeArtist artist;
  final AnimeThemesApi? api;
  final ThemePlayerController? controller;

  const ArtistThemesPage({
    super.key,
    required this.artist,
    this.api,
    this.controller,
  });

  @override
  State<ArtistThemesPage> createState() => _ArtistThemesPageState();
}

class _ArtistThemesPageState extends State<ArtistThemesPage> {
  late AnimeThemeArtist _artist = widget.artist;
  bool _loading = true;

  ThemePlayerController get _ctrl =>
      widget.controller ?? ThemePlayerController.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final slug = widget.artist.slug;
    if (slug.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    final fetched = await (widget.api ?? AnimeThemesApi.instance).fetchArtist(slug);
    if (!mounted) return;
    setState(() {
      if (fetched != null) _artist = fetched;
      _loading = false;
    });
  }

  String get _artistUrl => 'https://animethemes.moe/artist/${_artist.slug}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tracks = _artist.themes;

    return Scaffold(
      appBar: AppBar(
        actions: [
          if (_artist.slug.isNotEmpty) ...[
            IconButton(
              tooltip: 'Open in browser',
              icon: const Icon(Icons.open_in_new_rounded),
              onPressed: () => openLink(context, _artistUrl),
            ),
            IconButton(
              tooltip: 'Share',
              icon: const Icon(Icons.share_outlined),
              onPressed: () => Share.share(_artistUrl),
            ),
          ],
        ],
      ),
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              104 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              Center(
                child: Column(
                  children: [
                    ClipOval(
                      child: AppImage(
                        url: _artist.imageUrl,
                        width: 112,
                        height: 112,
                        fit: BoxFit.cover,
                        placeholderColor: scheme.surfaceContainerHighest,
                        errorWidget: (_) => Container(
                          width: 112,
                          height: 112,
                          color: scheme.surfaceContainerHighest,
                          child: Icon(Icons.person_rounded,
                              size: 48, color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _artist.name,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (!_loading && tracks.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${tracks.length} anime ${tracks.length == 1 ? 'theme' : 'themes'}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_artist.resources.isNotEmpty) ...[
                const SizedBox(height: 22),
                Text(
                  'Links',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final link in _artist.resources)
                      Material(
                        color: scheme.surfaceContainerHigh,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: scheme.outlineVariant.withValues(alpha: 0.3),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => openLink(context, link.url),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.open_in_new_rounded,
                                    size: 15, color: scheme.onSurfaceVariant),
                                const SizedBox(width: 6),
                                Text(
                                  link.site,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 22),
              Text(
                'Anime themes',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (tracks.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'No themes found for this artist.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                ListenableBuilder(
                  listenable: _ctrl,
                  builder: (context, _) => Column(
                    children: [
                      for (final track in tracks)
                        _ArtistThemeRow(
                          track: track,
                          isActive: _ctrl.current?.id == track.id &&
                              _ctrl.current?.slug == track.slug,
                          isPlaying: _ctrl.isPlaying,
                          onTap: () {
                            _ctrl.play(track, queue: tracks);
                            showThemePlayerSheet(context, controller: _ctrl);
                          },
                        ),
                    ],
                  ),
                ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: MediaQuery.paddingOf(context).bottom,
            child: ThemeMiniPlayerBar(controller: _ctrl),
          ),
        ],
      ),
    );
  }
}

class _ArtistThemeRow extends StatelessWidget {
  final AnimeThemeTrack track;
  final bool isActive;
  final bool isPlaying;
  final VoidCallback onTap;

  const _ArtistThemeRow({
    required this.track,
    required this.isActive,
    required this.isPlaying,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sub = [
      if (track.animeTitle.isNotEmpty) track.animeTitle,
      track.shortSlug,
    ].join(' · ');

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            AppImage(
              url: track.animeCoverUrl,
              width: 48,
              height: 48,
              borderRadius: BorderRadius.circular(10),
              placeholderColor: scheme.surfaceContainerHighest,
              errorWidget: (_) => Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.music_note_rounded,
                    size: 22, color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.songTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: isActive ? scheme.primary : scheme.onSurface,
                    ),
                  ),
                  if (sub.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      sub,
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
            const SizedBox(width: 8),
            Icon(
              isActive && isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: isActive ? scheme.primary : scheme.onSurface,
            ),
          ],
        ),
      ),
    );
  }
}
