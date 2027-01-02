import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/music_routes.dart';
import 'package:mywatchlist/screens/music/player/music_queue.dart';
import 'package:mywatchlist/screens/music/player/music_video.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_playback.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/theme_music/theme_cards.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

/// The full player ("now playing"): the song's big cover (or its video, only when asked for),
/// its artists and anime, the seek bar, the controls, and the queue under them ("Up next").
///
/// Driven by [ThemePlayer.instance] (what plays) and [MusicPlayback.instance] (which music
/// track it is); a song started from an anime page has no music track and shows what its
/// [ThemeTrack] knows. While it is on screen the floating player steps aside.
class MusicNowPlayingScreen extends StatefulWidget {
  const MusicNowPlayingScreen({super.key});

  /// Makes the video of a song (a fake in tests: no real video plays).
  @visibleForTesting
  static MusicVideo Function(String url) createVideo = VideoPlayerMusicVideo.new;

  @override
  State<MusicNowPlayingScreen> createState() => _MusicNowPlayingScreenState();
}

class _MusicNowPlayingScreenState extends State<MusicNowPlayingScreen> {
  final ScrollController _scroll = ScrollController();

  /// The video shown in place of the cover, and the song it belongs to.
  MusicVideo? _video;
  String? _videoTrackId;

  /// The seek bar's thumb while it is dragged (milliseconds).
  double? _dragging;

  /// This screen asked the floating player to step aside ([ThemePlayer.videoOpen]).
  bool _claimed = false;
  late final ThemePlayer _player = ThemePlayer.instance;

  @override
  void initState() {
    super.initState();
    _player.addListener(_onPlayer);
    unawaited(MusicLibrary.instance.ensureLoaded().catchError((_) {}));
  }

  @override
  void dispose() {
    _player.removeListener(_onPlayer);
    _video?.dispose();
    if (_claimed) {
      final player = _player;
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => player.videoOpen.value = false)
        ..scheduleFrame();
    }
    _scroll.dispose();
    super.dispose();
  }

  /// The floating player hides while this screen is the top page (it would cover the
  /// controls), and comes back under a page opened from here and once this one is closed.
  void _claimFloating(bool claim) {
    if (claim == _claimed) return;
    _claimed = claim;
    final player = _player;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_claimed == claim) player.videoOpen.value = claim;
    });
  }

  void _onPlayer() {
    final video = _video;
    if (video == null) return;
    if (_player.current?.id != _videoTrackId) {
      // Another song: its video is not this one.
      unawaited(_hideVideo(resume: false));
    } else if (_player.playing && video.playing) {
      // The sound came back (the notification): never both at once.
      unawaited(video.pause());
    }
  }

  /// Set while [_showVideo] waits for the sound to pause, so a second tap opens nothing.
  bool _openingVideo = false;

  /// Pauses the sound and plays the song's video from the same point, in place of the cover.
  Future<void> _showVideo(ThemeTrack track) async {
    if (_openingVideo || _video != null) return;
    _openingVideo = true;
    final from = _player.position.value;
    try {
      await _player.pause();
    } finally {
      _openingVideo = false;
    }
    if (!mounted || _video != null || _player.current?.id != track.id) return;
    final video = MusicNowPlayingScreen.createVideo(track.theme.main.video);
    video.addListener(_onVideo);
    setState(() {
      _video = video;
      _videoTrackId = track.id;
    });
    await video.start(from);
  }

  void _onVideo() {
    if (mounted) setState(() {});
  }

  /// Disposes the video; with [resume], the sound goes on from where the video was (when the
  /// video was playing).
  Future<void> _hideVideo({bool resume = true}) async {
    final video = _video;
    if (video == null) return;
    final at = video.position.value;
    final wasPlaying = video.playing;
    video.removeListener(_onVideo);
    if (mounted) {
      setState(() {
        _video = null;
        _videoTrackId = null;
      });
    } else {
      _video = null;
    }
    video.dispose();
    if (!resume || _player.current == null) return;
    await _player.seek(at);
    if (wasPlaying && !_player.playing) await _player.toggle();
  }

  Future<void> _next() async {
    await _hideVideo();
    await _player.next();
  }

  Future<void> _previous() async {
    await _hideVideo();
    await _player.previous();
  }

  Future<void> _jumpTo(int index) async {
    await _hideVideo(resume: false);
    await _player.jumpTo(index);
  }

  void _close() => Navigator.of(context).maybePop();

  void _browse() {
    final navigator = Navigator.of(context);
    navigator.pop();
    unawaited(MusicRoutes.home(navigator.context));
  }

  @override
  Widget build(BuildContext context) {
    _claimFloating(ModalRoute.of(context)?.isCurrent ?? true);
    return ListenableBuilder(
      listenable: Listenable.merge([_player, MusicPlayback.instance]),
      builder: (context, _) {
        final track = _player.current;
        if (track == null) return _empty(context);
        return _playing(context, track, MusicPlayback.instance.trackOf(track));
      },
    );
  }

  Widget _empty(BuildContext context) {
    final s = S.current;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: s.Close,
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          onPressed: _close,
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.music_note_rounded, size: 64, color: scheme.onSurfaceVariant),
              const SizedBox(height: 12),
              Text(s.Mn_Nothing_Playing, style: theme.textTheme.titleMedium),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _browse,
                icon: const Icon(Icons.library_music_rounded),
                label: Text(s.Mn_Browse_Music),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _playing(BuildContext context, ThemeTrack track, MusicTrack? music) {
    final scheme = Theme.of(context).colorScheme;
    final cover = music?.cover ?? track.cover;
    final queue = _player.queue;
    final at = queue.indexWhere((t) => t.id == track.id);
    final upNext = at < 0 ? 0 : queue.length - at - 1;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (cover != null) _Backdrop(url: cover),
          SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, box) {
                // The player fills the screen; the queue's title peeks under it.
                final peek = upNext > 0 ? 56.0 : 0.0;
                final height = math.max(box.maxHeight - peek, 560.0);
                return CustomScrollView(
                  controller: _scroll,
                  slivers: [
                    SliverToBoxAdapter(
                      child: SizedBox(height: height, child: _controlsPane(context, track, music, upNext > 0)),
                    ),
                    if (upNext > 0)
                      MusicQueueSliver(
                        player: _player,
                        playback: MusicPlayback.instance,
                        start: at + 1,
                        onJump: _jumpTo,
                      ),
                    SliverToBoxAdapter(
                      child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _controlsPane(BuildContext context, ThemeTrack track, MusicTrack? music, bool hasQueue) {
    final s = S.current;
    final video = _video;
    final radio = MusicPlayback.instance.radio;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: Row(
              children: [
                IconButton(
                  tooltip: s.Close,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
                  onPressed: _close,
                ),
                Expanded(child: Center(child: radio ? const _RadioBadge() : null)),
                if (music != null)
                  IconButton(
                    tooltip: s.Mn_Song_Menu,
                    icon: const Icon(Icons.more_vert_rounded),
                    onPressed: () => unawaited(showMusicTrackActions(context, music)),
                  )
                else
                  const SizedBox(width: 48),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: const Cubic(0.23, 1, 0.32, 1),
                child: video == null
                    ? _Artwork(key: ValueKey('cover ${track.id}'), url: music?.cover ?? track.cover)
                    : _VideoView(key: ValueKey('video ${track.id}'), video: video),
              ),
            ),
          ),
          _info(context, track, music),
          const SizedBox(height: 8),
          _seekBar(context),
          _controls(context),
          const SizedBox(height: 4),
          Row(
            children: [
              if (music != null)
                IconButton(
                  tooltip: s.Music_Add_Playlist,
                  icon: const Icon(Icons.playlist_add_rounded),
                  onPressed: () => unawaited(showAddToPlaylistSheet(context, [music])),
                )
              else
                const SizedBox(width: 48),
              Expanded(
                child: Center(
                  child: FilledButton.tonalIcon(
                    onPressed: () =>
                        unawaited(video == null ? _showVideo(track) : _hideVideo()),
                    icon: Icon(video == null
                        ? Icons.ondemand_video_rounded
                        : Icons.music_note_rounded),
                    label: Text(video == null ? s.Mn_Show_Video : s.Mn_Hide_Video),
                  ),
                ),
              ),
              if (hasQueue)
                IconButton(
                  tooltip: s.Mn_Up_Next,
                  icon: const Icon(Icons.queue_music_rounded),
                  onPressed: () => _scroll.animateTo(
                    _scroll.position.maxScrollExtent,
                    duration: const Duration(milliseconds: 280),
                    curve: const Cubic(0.23, 1, 0.32, 1),
                  ),
                )
              else
                const SizedBox(width: 48),
            ],
          ),
          SizedBox(height: hasQueue ? 4 : 16),
        ],
      ),
    );
  }

  Widget _info(BuildContext context, ThemeTrack track, MusicTrack? music) {
    final s = S.current;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.titleMedium?.copyWith(color: scheme.onSurfaceVariant);
    final performers = music?.performers ?? const <MusicArtistRef>[];
    final Widget? artists = performers.isNotEmpty
        ? Wrap(
            children: [
              for (final (i, p) in performers.indexed)
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => unawaited(MusicRoutes.artist(context, p.slug, name: p.name)),
                  child: Text(i == performers.length - 1 ? p.name : '${p.name}, ', style: muted),
                ),
            ],
          )
        : track.theme.artists.isNotEmpty
            ? Text(track.theme.artistLine,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: muted)
            : null;
    final episodes = track.theme.episodes;
    final animeLine = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ThemeBadge(track.theme.slug),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            music?.anime.title ?? track.animeTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600),
          ),
        ),
        if (episodes != null) ...[
          const SizedBox(width: 8),
          Text(s.Ath_Episodes(episodes),
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        ],
      ],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(track.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              if (artists != null) ...[const SizedBox(height: 2), artists],
              const SizedBox(height: 6),
              if (music != null)
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => unawaited(
                      MusicRoutes.anime(context, slug: music.anime.slug, title: music.anime.title)),
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: animeLine),
                )
              else
                animeLine,
              if (_player.failed)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(s.Ath_Play_Failed,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.error)),
                ),
            ],
          ),
        ),
        if (music != null)
          ListenableBuilder(
            listenable: MusicLibrary.instance,
            builder: (context, _) {
              final liked = MusicLibrary.instance.isLiked(music.key);
              return IconButton(
                tooltip: liked ? s.Music_Unlike : s.Music_Like,
                isSelected: liked,
                icon: const Icon(Icons.favorite_border_rounded),
                selectedIcon: Icon(Icons.favorite_rounded, color: scheme.primary),
                onPressed: () => unawaited(MusicLibrary.instance.toggleLike(music)),
              );
            },
          ),
      ],
    );
  }

  Widget _seekBar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final video = _video;
    final position = video?.position ?? _player.position;
    final total = (video != null ? video.duration : _player.duration)?.inMilliseconds ?? 0;
    final timeStyle = theme.textTheme.labelMedium
        ?.copyWith(color: scheme.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()]);
    return ValueListenableBuilder<Duration>(
      valueListenable: position,
      builder: (context, at, _) {
        final max = total > 0 ? total.toDouble() : 1.0;
        final value = (_dragging ?? at.inMilliseconds.toDouble()).clamp(0.0, max).toDouble();
        return Column(
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              ),
              child: Slider(
                value: total > 0 ? value : 0,
                max: max,
                onChanged: total > 0 ? (v) => setState(() => _dragging = v) : null,
                onChangeEnd: total > 0
                    ? (v) {
                        setState(() => _dragging = null);
                        final to = Duration(milliseconds: v.round());
                        unawaited(video != null ? video.seek(to) : _player.seek(to));
                      }
                    : null,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_clock(Duration(milliseconds: value.round())), style: timeStyle),
                Text(total > 0 ? _clock(Duration(milliseconds: total)) : '--:--', style: timeStyle),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _controls(BuildContext context) {
    final s = S.current;
    final scheme = Theme.of(context).colorScheme;
    final video = _video;
    final playing = video?.playing ?? _player.playing;
    final loading = video?.loading ?? _player.loading;
    final repeat = _player.repeat;
    Widget mode(String label, IconData icon, bool on, VoidCallback onTap) => IconButton(
          tooltip: label,
          isSelected: on,
          onPressed: onTap,
          icon: Icon(icon, color: scheme.onSurfaceVariant),
          selectedIcon: Icon(icon, color: scheme.primary),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        mode(s.Ath_Shuffle, Icons.shuffle_rounded, _player.shuffle,
            () => unawaited(_player.toggleShuffle())),
        IconButton(
          tooltip: s.Previous,
          iconSize: 38,
          icon: const Icon(Icons.skip_previous_rounded),
          onPressed: () => unawaited(_previous()),
        ),
        SizedBox.square(
          dimension: 72,
          child: Stack(
            alignment: Alignment.center,
            children: [
              IconButton.filled(
                tooltip: playing ? s.Ath_Pause : s.Ath_Play,
                iconSize: 40,
                style: IconButton.styleFrom(fixedSize: const Size.square(68)),
                icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                onPressed: () => unawaited(video != null ? video.toggle() : _player.toggle()),
              ),
              if (loading)
                IgnorePointer(
                  child: SizedBox.square(
                    dimension: 72,
                    child: CircularProgressIndicator(strokeWidth: 3, color: scheme.primary),
                  ),
                ),
            ],
          ),
        ),
        IconButton(
          tooltip: s.Next,
          iconSize: 38,
          icon: const Icon(Icons.skip_next_rounded),
          onPressed: _player.hasNext || repeat != ThemeRepeat.off ? () => unawaited(_next()) : null,
        ),
        mode(
          switch (repeat) {
            ThemeRepeat.off => s.Ath_Repeat_Off,
            ThemeRepeat.all => s.Ath_Repeat_All,
            ThemeRepeat.one => s.Ath_Repeat_One,
          },
          repeat == ThemeRepeat.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
          repeat != ThemeRepeat.off,
          () => unawaited(_player.cycleRepeat()),
        ),
      ],
    );
  }
}

/// `3:07`, `1:02:05`.
String _clock(Duration d) {
  final m = d.inMinutes.remainder(60).toString();
  final sec = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:${m.padLeft(2, '0')}:$sec' : '$m:$sec';
}

/// The cover, blurred and faded into the page's color.
class _Backdrop extends StatelessWidget {
  final String url;

  const _Backdrop({required this.url});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40, tileMode: TileMode.clamp),
          child: AppImage(url: url, fit: BoxFit.cover, errorWidget: (_) => const SizedBox.shrink()),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                scheme.surface.withValues(alpha: .45),
                scheme.surface.withValues(alpha: .8),
                scheme.surface,
              ],
              stops: const [0, .55, .9],
            ),
          ),
        ),
      ],
    );
  }
}

/// The song's cover, as big as the space allows, rounded, with a soft shadow.
class _Artwork extends StatelessWidget {
  final String? url;

  const _Artwork({super.key, required this.url});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final side = math.min(box.maxWidth, box.maxHeight);
          return Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .3),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: MusicCover(url: url, size: side, radius: 20),
            ),
          );
        },
      );
}

/// The song's video in place of the cover: a tap plays or pauses it.
class _VideoView extends StatelessWidget {
  final MusicVideo video;

  const _VideoView({super.key, required this.video});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final theme = Theme.of(context);
    return Center(
      child: AspectRatio(
        aspectRatio: video.aspectRatio,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ColoredBox(
            color: Colors.black,
            child: GestureDetector(
              onTap: () => unawaited(video.toggle()),
              child: Stack(
                fit: StackFit.expand,
                alignment: Alignment.center,
                children: [
                  if (!video.failed) video.view(context),
                  if (video.failed)
                    Center(
                      child: Text(s.Mn_Video_Failed,
                          style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white)),
                    )
                  else if (video.loading)
                    const Center(child: CircularProgressIndicator(color: Colors.white))
                  else if (!video.playing)
                    const Center(
                      child: Icon(Icons.play_arrow_rounded, size: 64, color: Colors.white),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RadioBadge extends StatelessWidget {
  const _RadioBadge();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.radio_rounded, size: 16, color: scheme.onSecondaryContainer),
          const SizedBox(width: 6),
          Text(S.current.Mn_Radio,
              style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSecondaryContainer)),
        ],
      ),
    );
  }
}
