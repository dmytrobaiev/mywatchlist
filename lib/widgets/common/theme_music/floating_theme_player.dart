import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/music_routes.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/theme_music/theme_cards.dart';
import 'package:mywatchlist/widgets/common/theme_music/theme_video.dart';

const _ease = Cubic(0.23, 1, 0.32, 1);
const _duration = Duration(milliseconds: 260);

/// The music player of the openings and endings, floating over every page of the app while a
/// playlist is loaded (#500).
///
/// A vertical bar in a corner of the screen: the button that opens the panel, previous, the
/// song's cover as a spinning disc (tap: play/pause; the ring is the progress), next. The
/// panel opens towards the middle of the screen: the song, the artist and the anime, shuffle,
/// repeat, the video and the close button. The bar can be dragged: it goes to the nearest
/// corner, which is saved (the "Music player position" setting).
class FloatingThemePlayer extends StatefulWidget {
  final NavigatorState? Function() navigator;

  const FloatingThemePlayer({super.key, required this.navigator});

  static const double barWidth = 56;
  static const double barHeight = 224;

  @override
  State<FloatingThemePlayer> createState() => _FloatingThemePlayerState();
}

class _FloatingThemePlayerState extends State<FloatingThemePlayer> {
  bool _expanded = false;

  /// While dragging, the bar's top-left corner; null when it sits in its corner.
  Offset? _drag;

  /// The corner it was dropped in, until the setting says the same.
  ThemePlayerCorner? _dropped;

  ThemePlayerCorner _corner(BuildContext context) {
    try {
      return context.select((PreferencesBloc b) => b.state.content.themePlayerCorner);
    } catch (_) {
      return Preferences.content.themePlayerCorner;
    }
  }

  static bool _left(ThemePlayerCorner c) =>
      c == ThemePlayerCorner.topLeft || c == ThemePlayerCorner.bottomLeft;
  static bool _top(ThemePlayerCorner c) =>
      c == ThemePlayerCorner.topLeft || c == ThemePlayerCorner.topRight;

  /// Top-left point of the bar in [corner]: off the edges, under the app bar at the top, above
  /// a bottom bar at the bottom.
  static Offset _origin(ThemePlayerCorner corner, Size size, EdgeInsets padding) {
    const margin = 12.0;
    final x = _left(corner)
        ? padding.left + margin
        : size.width - padding.right - margin - FloatingThemePlayer.barWidth;
    final y = _top(corner)
        ? padding.top + kToolbarHeight + margin
        : size.height - padding.bottom - 84 - FloatingThemePlayer.barHeight;
    return Offset(x, y);
  }

  /// Whether dragging the bar to [at] pushes at least 25% of it outside the
  /// top or bottom edge of the screen.
  static bool _inDismissZone(Offset at, Size size, EdgeInsets padding) {
    const threshold = FloatingThemePlayer.barHeight * 0.25;
    return at.dy < -threshold ||
        at.dy + FloatingThemePlayer.barHeight > size.height + threshold;
  }

  /// Whether releasing the bar at [at] should close/stop the player.
  static bool _shouldDismiss(
      Offset at, Size size, EdgeInsets padding, DragEndDetails details) {
    return _inDismissZone(at, size, padding);
  }

  void _dragEnd(Size size, EdgeInsets padding, DragEndDetails details) {
    final at = _drag;
    if (at == null) return;
    if (_shouldDismiss(at, size, padding, details)) {
      setState(() {
        _drag = null;
        _expanded = false;
      });
      ThemePlayer.instance.stop();
      return;
    }
    // Where the bar is heading: its centre plus a little of the fling.
    final centre = at +
        const Offset(FloatingThemePlayer.barWidth / 2, FloatingThemePlayer.barHeight / 2) +
        details.velocity.pixelsPerSecond * .15;
    final left = centre.dx < size.width / 2;
    final top = centre.dy < size.height / 2;
    final corner = top
        ? (left ? ThemePlayerCorner.topLeft : ThemePlayerCorner.topRight)
        : (left ? ThemePlayerCorner.bottomLeft : ThemePlayerCorner.bottomRight);
    setState(() {
      _drag = null;
      _dropped = corner;
    });
    try {
      context
          .read<PreferencesBloc>()
          .add(ContentPreferencesChanged((p) => p.copyWith(themePlayerCorner: corner)));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final player = ThemePlayer.instance;
    final saved = _corner(context);
    if (_dropped == saved) _dropped = null;
    final corner = _dropped ?? saved;
    return ListenableBuilder(
      listenable: Listenable.merge([player, player.videoOpen]),
      builder: (context, _) {
        final track = player.current;
        final media = MediaQuery.of(context);
        final size = media.size;
        final padding = media.padding;
        final visible = track != null && !player.videoOpen.value;
        final origin = _drag ?? _origin(corner, size, padding);
        final dismissing = _drag != null && _inDismissZone(origin, size, padding);
        final left = _drag == null
            ? _left(corner)
            : origin.dx + FloatingThemePlayer.barWidth / 2 < size.width / 2;
        final panelWidth = (size.width - FloatingThemePlayer.barWidth - 36).clamp(0.0, 300.0);

        final bar = _Bar(
          track: track,
          left: left,
          expanded: _expanded,
          onExpand: () => setState(() => _expanded = !_expanded),
        );
        final panel = AnimatedContainer(
          duration: _duration,
          curve: _ease,
          width: _expanded ? panelWidth : 0,
          height: FloatingThemePlayer.barHeight,
          child: ClipRect(
            child: OverflowBox(
              alignment: left ? Alignment.centerLeft : Alignment.centerRight,
              minWidth: panelWidth,
              maxWidth: panelWidth,
              child: AnimatedOpacity(
                duration: _duration,
                curve: _ease,
                opacity: _expanded ? 1 : 0,
                child: track == null
                    ? const SizedBox.shrink()
                    : _Panel(
                        track: track,
                        navigator: widget.navigator,
                        onOpen: () {
                          setState(() => _expanded = false);
                          final context = widget.navigator()?.context;
                          if (context != null) MusicRoutes.nowPlaying(context);
                        },
                        onClose: () {
                          setState(() => _expanded = false);
                          player.stop();
                        },
                      ),
              ),
            ),
          ),
        );

        return Stack(
          children: [
            AnimatedPositioned(
              duration: _drag == null ? _duration : Duration.zero,
              curve: _ease,
              left: left ? origin.dx : null,
              right: left ? null : size.width - origin.dx - FloatingThemePlayer.barWidth,
              top: origin.dy,
              child: IgnorePointer(
                ignoring: !visible,
                child: AnimatedScale(
                  scale: !visible ? .85 : (dismissing ? .9 : 1),
                  duration: _duration,
                  curve: _ease,
                  alignment: left ? Alignment.centerLeft : Alignment.centerRight,
                  child: AnimatedOpacity(
                    opacity: !visible ? 0 : (dismissing ? .45 : 1),
                    duration: const Duration(milliseconds: 180),
                    child: GestureDetector(
                      onPanStart: (_) => setState(() {
                        _expanded = false;
                        _drag = origin;
                      }),
                      onPanUpdate: (d) => setState(() => _drag = (_drag ?? origin) + d.delta),
                      onPanEnd: (d) => _dragEnd(size, padding, d),
                      child: Material(
                        type: MaterialType.transparency,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          textDirection: TextDirection.ltr,
                          children: left ? [bar, panel] : [panel, bar],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The vertical bar: open/close the panel, previous, the disc, next.
class _Bar extends StatelessWidget {
  final ThemeTrack? track;
  final bool left;
  final bool expanded;
  final VoidCallback onExpand;

  const _Bar(
      {required this.track, required this.left, required this.expanded, required this.onExpand});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final scheme = Theme.of(context).colorScheme;
    final player = ThemePlayer.instance;
    Widget button(String label, Widget icon, VoidCallback? onTap) => Semantics(
          button: true,
          label: label,
          child: InkResponse(
            onTap: onTap,
            radius: 24,
            child: SizedBox(width: 48, height: 40, child: Center(child: icon)),
          ),
        );
    return Container(
      width: FloatingThemePlayer.barWidth,
      height: FloatingThemePlayer.barHeight,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: .28),
              blurRadius: 16,
              offset: const Offset(0, 6)),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          button(
            expanded ? s.Ath_Less : s.Ath_More,
            AnimatedRotation(
              turns: (expanded ? .5 : 0) + (left ? 0 : .5),
              duration: _duration,
              curve: _ease,
              child: Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ),
            onExpand,
          ),
          button(
            s.Previous,
            RotatedBox(
                quarterTurns: 1, child: Icon(Icons.skip_previous_rounded, color: scheme.onSurface)),
            player.previous,
          ),
          if (track != null) _Disc(track: track!),
          button(
            s.Next,
            RotatedBox(
              quarterTurns: 1,
              child: Icon(Icons.skip_next_rounded,
                  color:
                      player.hasNext ? scheme.onSurface : scheme.onSurface.withValues(alpha: .35)),
            ),
            player.hasNext ? player.next : null,
          ),
        ],
      ),
    );
  }
}

/// The song's cover as a record: it spins while the music plays, the ring around it is the
/// progress, a tap plays or pauses.
class _Disc extends StatefulWidget {
  final ThemeTrack track;

  const _Disc({required this.track});

  @override
  State<_Disc> createState() => _DiscState();
}

class _DiscState extends State<_Disc> with SingleTickerProviderStateMixin {
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 8));

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = ThemePlayer.instance;
    final scheme = Theme.of(context).colorScheme;
    final s = S.current;
    final turning = player.playing && !player.loading;
    if (turning && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!turning && _spin.isAnimating) {
      _spin.stop();
    }
    final cover = widget.track.cover;
    return Semantics(
      button: true,
      label: player.playing ? s.Ath_Pause : s.Ath_Play,
      child: GestureDetector(
        onTap: player.toggle,
        child: SizedBox.square(
          dimension: 52,
          child: Stack(
            alignment: Alignment.center,
            children: [
              ValueListenableBuilder<Duration>(
                valueListenable: player.position,
                builder: (_, position, __) {
                  final total = player.duration?.inMilliseconds ?? 0;
                  return SizedBox.square(
                    dimension: 52,
                    child: CircularProgressIndicator(
                      value: player.loading
                          ? null
                          : total <= 0
                              ? 0
                              : (position.inMilliseconds / total).clamp(0.0, 1.0).toDouble(),
                      strokeWidth: 2.5,
                      backgroundColor: scheme.outlineVariant.withValues(alpha: .4),
                    ),
                  );
                },
              ),
              RotationTransition(
                turns: _spin,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.black),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (cover != null)
                        AppImage(url: cover, width: 44, height: 44, fit: BoxFit.cover)
                      else
                        Icon(Icons.music_note_rounded, color: scheme.primary),
                      // The hole of the record.
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.surfaceContainerHigh,
                          border: Border.all(color: Colors.black.withValues(alpha: .5), width: 1.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!player.playing)
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: .45),
                  ),
                  child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 26),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The panel next to the bar: the song, its artist and anime, then shuffle, repeat, video and
/// close.
class _Panel extends StatelessWidget {
  final ThemeTrack track;
  final NavigatorState? Function() navigator;
  final VoidCallback onClose;

  /// Opens the full player.
  final VoidCallback onOpen;

  const _Panel(
      {required this.track, required this.navigator, required this.onOpen, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final player = ThemePlayer.instance;
    final repeatLabel = switch (player.repeat) {
      ThemeRepeat.off => s.Ath_Repeat_Off,
      ThemeRepeat.all => s.Ath_Repeat_All,
      ThemeRepeat.one => s.Ath_Repeat_One,
    };
    Widget toggle(String label, IconData icon, bool on, VoidCallback onTap) => Semantics(
          button: true,
          toggled: on,
          label: label,
          child: InkResponse(
            onTap: onTap,
            radius: 24,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? scheme.primaryContainer : Colors.transparent,
              ),
              child: Icon(icon, color: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
            ),
          ),
        );
    final backdrop = track.animeCover ?? track.cover;
    final glassBorder =
        (theme.brightness == Brightness.dark ? Colors.white : Colors.black).withValues(alpha: .12);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: .28),
              blurRadius: 16,
              offset: const Offset(0, 6)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Glass: the anime's cover, barely blurred, so it stays recognisable; the tint keeps the
            // text and buttons readable at the top and bottom.
            ColoredBox(color: scheme.surfaceContainerHigh),
            if (backdrop != null)
              ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 2.5, sigmaY: 2.5, tileMode: TileMode.clamp),
                child: Transform.scale(
                  scale: 1.04,
                  child: AppImage(
                      url: backdrop, fit: BoxFit.cover, alignment: const Alignment(0, -.35)),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    scheme.surface.withValues(alpha: .55),
                    scheme.surface.withValues(alpha: .25),
                    scheme.surface.withValues(alpha: .6),
                  ],
                ),
                border: Border.all(color: glassBorder),
                borderRadius: BorderRadius.circular(24),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: _content(context, track, toggle, repeatLabel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    ThemeTrack track,
    Widget Function(String, IconData, bool, VoidCallback) toggle,
    String repeatLabel,
  ) {
    final s = S.current;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final player = ThemePlayer.instance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ThemeBadge(track.theme.slug),
            const Spacer(),
            Semantics(
              button: true,
              label: s.Mn_Open_Player,
              child: InkResponse(
                onTap: onOpen,
                radius: 20,
                child: Icon(Icons.open_in_full_rounded, size: 20, color: scheme.onSurface),
              ),
            ),
            const SizedBox(width: 14),
            Semantics(
              button: true,
              label: s.Ath_Stop,
              child: InkResponse(
                onTap: onClose,
                radius: 20,
                child: Icon(Icons.close_rounded, color: scheme.onSurface),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: onOpen,
          child: Text(track.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ),
        if (track.theme.artists.isNotEmpty)
          Text(track.theme.artistLine,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurface.withValues(alpha: .8))),
        const SizedBox(height: 8),
        // The anime the playlist comes from (its cover is the panel's background).
        Text(track.animeTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.primary, fontWeight: FontWeight.w700, height: 1.25)),
        if (player.failed)
          Text(s.Ath_Play_Failed, style: theme.textTheme.bodySmall?.copyWith(color: scheme.error)),
        const Spacer(),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            toggle(s.Ath_Shuffle, Icons.shuffle_rounded, player.shuffle, player.toggleShuffle),
            toggle(
              repeatLabel,
              player.repeat == ThemeRepeat.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
              player.repeat != ThemeRepeat.off,
              player.cycleRepeat,
            ),
            toggle(s.Ath_Watch_Video, Icons.ondemand_video_rounded, false, () {
              final context = navigator()?.context;
              if (context != null) showThemeVideo(context, track);
            }),
          ],
        ),
      ],
    );
  }
}
