import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/media_cards.dart';

/// The openings (or endings) of an anime as a row of [ThemeCard]s; a tap plays the whole
/// [playlist] (every song of the anime) from that song.
class ThemeRow extends StatelessWidget {
  /// Songs shown in this row.
  final List<ThemeTrack> tracks;

  /// Every song of the anime, in order: what plays.
  final List<ThemeTrack> playlist;
  final double horizPadding;

  const ThemeRow({
    super.key,
    required this.tracks,
    required this.playlist,
    required this.horizPadding,
  });

  @override
  Widget build(BuildContext context) => CardRow(
        count: tracks.length,
        horizPadding: horizPadding,
        itemBuilder: (_, i) => ThemeCard(
          track: tracks[i],
          onPlay: () {
            final index = playlist.indexWhere((t) => t.id == tracks[i].id);
            ThemePlayer.instance.playFrom(
              index < 0 ? [tracks[i]] : playlist,
              index < 0 ? 0 : index,
            );
          },
        ),
      );
}

/// One opening or ending, as the video cards: the song's cover over its own blurred picture,
/// the play button, the number (OP1) and the episodes; the song and the artist under it.
/// A song marked as a spoiler is blurred until a first tap. A long press copies
/// "song - artist".
class ThemeCard extends StatefulWidget {
  final ThemeTrack track;
  final VoidCallback onPlay;

  const ThemeCard({super.key, required this.track, required this.onPlay});

  @override
  State<ThemeCard> createState() => _ThemeCardState();
}

class _ThemeCardState extends State<ThemeCard> {
  late bool _hidden = widget.track.theme.spoiler;

  @override
  Widget build(BuildContext context) {
    final t = widget.track;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = S.current;
    return ListenableBuilder(
      listenable: ThemePlayer.instance,
      builder: (context, _) {
        final player = ThemePlayer.instance;
        final current = player.current?.id == t.id;
        final playing = current && player.playing;
        final loading = current && player.loading;
        Widget blur(Widget child) => _hidden
            ? ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7), child: child)
            : child;
        return SizedBox(
          width: mediaCardWidth,
          child: InkWell(
            borderRadius: const BorderRadius.all(Radius.circular(8)),
            onTap: () {
              if (_hidden) {
                setState(() => _hidden = false);
              } else {
                widget.onPlay();
              }
            },
            onLongPress: () => Clipboard.setData(ClipboardData(
              text: [t.title, if (t.theme.artists.isNotEmpty) t.theme.artistLine].join(' - '),
            )),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  alignment: Alignment.center,
                  children: [
                    blur(ThemePicture(track: t, width: mediaCardWidth, height: mediaPictureHeight)),
                    if (current)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.all(Radius.circular(8)),
                            border: Border.all(color: scheme.primary, width: 2.5),
                          ),
                        ),
                      ),
                    if (_hidden)
                      Text(s.Ath_Spoiler_Tap,
                          style: theme.textTheme.labelLarge?.copyWith(color: Colors.white))
                    else
                      Semantics(
                        button: true,
                        label: playing ? s.Ath_Pause : s.Ath_Play,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: current ? scheme.primary : Colors.black.withValues(alpha: .55),
                            shape: BoxShape.circle,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: loading
                                ? SizedBox.square(
                                    dimension: 36,
                                    child: Padding(
                                      padding: const EdgeInsets.all(7),
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2.5, color: scheme.onPrimary),
                                    ),
                                  )
                                : Icon(
                                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                    size: 36,
                                    color: current ? scheme.onPrimary : Colors.white,
                                  ),
                          ),
                        ),
                      ),
                    Positioned(left: 6, top: 6, child: ThemeBadge(t.theme.slug)),
                    if (t.theme.main.episodes != null)
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: _Chip(s.Ath_Episodes(t.theme.main.episodes!)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                blur(Text(t.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall)),
                if (t.theme.artists.isNotEmpty)
                  blur(Text(
                    t.theme.artistLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  )),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The song's square cover on a blurred, darkened copy of itself (album art is square, the
/// card 16:9); the anime's cover when the song has none.
class ThemePicture extends StatelessWidget {
  final ThemeTrack track;
  final double width;
  final double height;

  const ThemePicture({super.key, required this.track, required this.width, required this.height});

  @override
  Widget build(BuildContext context) {
    final url = track.cover;
    if (url == null) {
      return EpisodePicture(url: null, number: null, width: width, height: height);
    }
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(8)),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 14, sigmaY: 14, tileMode: TileMode.clamp),
              child: AppImage(url: url, fit: BoxFit.cover, placeholderColor: scheme.surfaceContainerHighest),
            ),
            ColoredBox(color: Colors.black.withValues(alpha: .3)),
            Center(
              child: AppImage(
                url: url,
                width: height,
                height: height,
                fit: BoxFit.cover,
                placeholderColor: scheme.surfaceContainerHighest,
                errorWidget: (_) => const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "OP1", "ED2".
class ThemeBadge extends StatelessWidget {
  final String label;

  const ThemeBadge(this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(6)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: Text(
          label,
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(color: scheme.onPrimary, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String text;

  const _Chip(this.text);

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: .6),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(text,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white)),
        ),
      );
}
