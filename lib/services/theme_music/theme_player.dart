import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:mywatchlist/services/api/meta/meta_api.dart';

/// One song of the playlist: an opening or ending and the anime it comes from.
@immutable
class ThemeTrack {
  final MetaTheme theme;
  final int animeId;
  final String animeTitle;

  /// Shown when the song has no cover.
  final String? animeCover;

  const ThemeTrack({
    required this.theme,
    required this.animeId,
    required this.animeTitle,
    this.animeCover,
  });

  String get id => '$animeId/${theme.slug}';
  String? get cover => theme.cover ?? animeCover;
  String get title => theme.title ?? theme.slug;

  /// "YOASOBI", else the anime's title (the notification always has a second line).
  String get subtitle => theme.artists.isNotEmpty ? theme.artistLine : animeTitle;
}

enum ThemeRepeat { off, all, one }

/// What [ThemePlayer] needs from an audio engine; [JustAudioBackend] in the app, a fake in
/// tests.
abstract class ThemeAudioBackend {
  Future<void> setQueue(List<ThemeTrack> tracks, int index);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position, {int? index});
  Future<void> next();
  Future<void> previous();
  Future<void> setShuffle(bool enabled);
  Future<void> setRepeat(ThemeRepeat repeat);
  Future<void> stop();
  Future<void> dispose();

  /// Index in the queue of the song playing.
  Stream<int?> get indexStream;
  Stream<bool> get playingStream;

  /// Loading or buffering.
  Stream<bool> get loadingStream;

  /// True once the last song of the queue ended (repeat off).
  Stream<bool> get completedStream;
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  bool get hasNext;
  bool get hasPrevious;

  /// Puts [tracks] in the queue before [index] (the queue's end when [index] is its length).
  Future<void> insert(int index, List<ThemeTrack> tracks) async {}

  /// Takes the song at [index] out of the queue.
  Future<void> removeAt(int index) async {}

  /// Moves the song at [from] to [to].
  Future<void> move(int from, int to) async {}
}

/// just_audio with just_audio_background: the queue plays on with the screen off or the app
/// in the background, with a media notification (cover, song, artist, anime).
class JustAudioBackend implements ThemeAudioBackend {
  final AudioPlayer _player = AudioPlayer();

  static AudioSource _source(ThemeTrack t) => AudioSource.uri(
        Uri.parse(t.theme.main.listenUrl),
        tag: MediaItem(
          id: t.id,
          title: t.title,
          artist: t.subtitle,
          album: t.animeTitle,
          artUri: t.cover == null ? null : Uri.tryParse(t.cover!),
        ),
      );

  @override
  Future<void> setQueue(List<ThemeTrack> tracks, int index) =>
      _player.setAudioSources(tracks.map(_source).toList(), initialIndex: index);
  @override
  Future<void> play() async {
    // just_audio's play() completes when playback stops: do not wait for it.
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration position, {int? index}) => _player.seek(position, index: index);
  @override
  Future<void> next() => _player.seekToNext();
  @override
  Future<void> previous() => _player.seekToPrevious();
  @override
  Future<void> setShuffle(bool enabled) async {
    if (enabled) await _player.shuffle();
    await _player.setShuffleModeEnabled(enabled);
  }

  @override
  Future<void> setRepeat(ThemeRepeat repeat) => _player.setLoopMode(switch (repeat) {
        ThemeRepeat.off => LoopMode.off,
        ThemeRepeat.all => LoopMode.all,
        ThemeRepeat.one => LoopMode.one,
      });
  @override
  Future<void> stop() => _player.stop();
  @override
  Future<void> dispose() => _player.dispose();
  @override
  Stream<int?> get indexStream => _player.currentIndexStream;
  @override
  Stream<bool> get playingStream => _player.playingStream;
  @override
  Stream<bool> get loadingStream => _player.processingStateStream.map(
      (s) => s == ProcessingState.loading || s == ProcessingState.buffering);
  @override
  Stream<bool> get completedStream =>
      _player.processingStateStream.map((s) => s == ProcessingState.completed);
  @override
  Stream<Duration> get positionStream => _player.positionStream;
  @override
  Stream<Duration?> get durationStream => _player.durationStream;
  @override
  bool get hasNext => _player.hasNext;
  @override
  bool get hasPrevious => _player.hasPrevious;
  @override
  Future<void> insert(int index, List<ThemeTrack> tracks) =>
      _player.insertAudioSources(index, tracks.map(_source).toList());
  @override
  Future<void> removeAt(int index) => _player.removeAudioSourceAt(index);
  @override
  Future<void> move(int from, int to) => _player.moveAudioSource(from, to);
}

/// The app's music player of openings and endings (#500): one for the whole app, so the music
/// goes on outside the anime page, on the home screen of the phone and with the screen off.
///
/// Tapping a song of an anime makes that anime's songs the playlist (a song of another anime
/// replaces it). It plays to the end of the playlist, or loops with [repeat]; [shuffle] mixes
/// it. [stop] (the player's close button, or switching account) empties it and hides the
/// floating player. Closing the app from the recent apps stops the music (Android service
/// `stopWithTask`).
class ThemePlayer extends ChangeNotifier {
  static ThemePlayer instance = ThemePlayer();

  final ThemeAudioBackend Function() _createBackend;
  ThemeAudioBackend? _backend;
  final List<StreamSubscription<Object?>> _subs = [];

  ThemePlayer({ThemeAudioBackend Function()? backend})
      : _createBackend = backend ?? JustAudioBackend.new;

  List<ThemeTrack> _queue = const [];
  List<ThemeTrack> get queue => _queue;

  int? _index;
  ThemeTrack? get current {
    final i = _index;
    return i == null || i >= _queue.length ? null : _queue[i];
  }

  bool _playing = false;
  bool get playing => _playing;

  bool _loading = false;
  bool get loading => _loading;

  /// The playlist did not load.
  bool _failed = false;
  bool get failed => _failed;

  Duration? _duration;
  Duration? get duration => _duration;

  bool _shuffle = false;
  bool get shuffle => _shuffle;

  ThemeRepeat _repeat = ThemeRepeat.off;
  ThemeRepeat get repeat => _repeat;

  /// The video of a song is open: the floating player steps aside.
  final ValueNotifier<bool> videoOpen = ValueNotifier(false);

  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);

  bool isCurrent(int animeId, MetaTheme theme) => current?.id == '$animeId/${theme.slug}';

  bool get hasNext => _backend?.hasNext ?? false;
  bool get hasPrevious => _backend?.hasPrevious ?? false;

  ThemeAudioBackend _engine() {
    final existing = _backend;
    if (existing != null) return existing;
    final created = _createBackend();
    _subs
      ..add(created.indexStream.listen((i) {
        if (i == null || i == _index) return;
        _index = i;
        notifyListeners();
      }))
      ..add(created.playingStream.listen((p) {
        if (p == _playing) return;
        _playing = p;
        notifyListeners();
      }))
      ..add(created.loadingStream.listen((l) {
        if (l == _loading) return;
        _loading = l;
        notifyListeners();
      }))
      ..add(created.completedStream.listen((done) {
        if (!done) return;
        // End of the playlist: back to the first song, paused; play starts it again.
        _playing = false;
        notifyListeners();
        created.pause().then((_) => created.seek(Duration.zero, index: 0));
      }))
      ..add(created.positionStream.listen((p) => position.value = p))
      ..add(created.durationStream.listen((d) {
        _duration = d;
        notifyListeners();
      }));
    return _backend = created;
  }

  /// Plays [playlist] from [index]; on the song already playing, pauses or resumes it.
  Future<void> playFrom(List<ThemeTrack> playlist, int index) async {
    if (playlist.isEmpty) return;
    final target = playlist[index];
    if (current?.id == target.id && !_failed) return toggle();
    final engine = _engine();
    final samePlaylist = listEquals(_queue.map((t) => t.id).toList(),
        playlist.map((t) => t.id).toList());
    _index = index;
    _failed = false;
    _playing = true;
    _loading = true;
    _duration = null;
    position.value = Duration.zero;
    notifyListeners();
    try {
      if (samePlaylist) {
        await engine.seek(Duration.zero, index: index);
      } else {
        var list = playlist;
        var start = index;
        if (_shuffle) {
          // Shuffle on: the song tapped first, the others mixed after it.
          _unshuffled = [for (final t in playlist) t.id];
          list = [target, ...([...playlist]..removeAt(index))..shuffle()];
          start = 0;
          _index = 0;
        } else {
          _unshuffled = null;
        }
        _queue = List.unmodifiable(list);
        notifyListeners();
        await engine.setQueue(_queue, start);
        await engine.setShuffle(false);
        await engine.setRepeat(_repeat);
      }
      await engine.play();
    } catch (e) {
      if (kDebugMode) debugPrint('ThemePlayer: ${target.theme.main.listenUrl}: $e');
      _failed = true;
      _playing = false;
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> toggle() async {
    final engine = _backend;
    if (current == null || engine == null) return;
    if (_playing) {
      _playing = false;
      notifyListeners();
      await engine.pause();
    } else {
      _playing = true;
      notifyListeners();
      await engine.play();
    }
  }

  Future<void> pause() async {
    if (_playing) await toggle();
  }

  Future<void> next() async => _backend?.next();

  /// The previous song, or the start of this one after its first 3 seconds (as music apps).
  Future<void> previous() async {
    if (position.value > const Duration(seconds: 3) || !hasPrevious) {
      await seek(Duration.zero);
    } else {
      await _backend?.previous();
    }
  }

  Future<void> seek(Duration to) async {
    position.value = to;
    await _backend?.seek(to);
  }

  /// The queue's order before shuffle (ids), restored when shuffle is turned off.
  List<String>? _unshuffled;

  /// Shuffle mixes the songs after the one playing in the queue itself (so the queue shows what
  /// really plays next); turning it off puts the queue back in its order, the song playing
  /// going on.
  Future<void> toggleShuffle() async {
    _shuffle = !_shuffle;
    notifyListeners();
    final i = _index;
    if (i == null || _queue.length < 2) {
      if (!_shuffle) _unshuffled = null;
      return;
    }
    if (_shuffle) {
      _unshuffled = [for (final t in _queue) t.id];
      final rest = _queue.sublist(i + 1).map((t) => t.id).toList()..shuffle();
      await _reorderTo([for (final t in _queue.take(i + 1)) t.id, ...rest]);
    } else {
      final before = _unshuffled ?? const <String>[];
      _unshuffled = null;
      final have = {for (final t in _queue) t.id};
      final order = [for (final id in before) if (have.remove(id)) id, ...have];
      await _reorderTo(order);
    }
  }

  /// Moves songs until the queue is in [ids]' order (ids of the queue).
  Future<void> _reorderTo(List<String> ids) async {
    for (var to = 0; to < ids.length; to++) {
      final from = _queue.indexWhere((t) => t.id == ids[to]);
      if (from > to) await move(from, to);
    }
  }

  /// Off, the whole playlist, this song.
  Future<void> cycleRepeat() async {
    _repeat = ThemeRepeat.values[(_repeat.index + 1) % ThemeRepeat.values.length];
    notifyListeners();
    await _backend?.setRepeat(_repeat);
  }

  /// Plays [tracks] right after the song playing (starts them when nothing plays). Songs
  /// already in the queue are left where they are.
  Future<void> playNext(List<ThemeTrack> tracks) async {
    final i = _index;
    if (i == null || _queue.isEmpty) return playFrom(tracks, 0);
    await _insertAt(i + 1, tracks);
  }

  /// Adds [tracks] at the end of the queue (starts them when nothing plays).
  Future<void> addToQueue(List<ThemeTrack> tracks) async {
    if (_index == null || _queue.isEmpty) return playFrom(tracks, 0);
    await _insertAt(_queue.length, tracks);
  }

  Future<void> _insertAt(int at, List<ThemeTrack> tracks) async {
    final have = {for (final t in _queue) t.id};
    final fresh = [for (final t in tracks) if (have.add(t.id)) t];
    if (fresh.isEmpty) return;
    _queue = List.unmodifiable([..._queue.sublist(0, at), ...fresh, ..._queue.sublist(at)]);
    notifyListeners();
    await _backend?.insert(at, fresh);
  }

  /// Takes the song at [index] out of the queue; the song playing stops the player.
  Future<void> removeAt(int index) async {
    if (index < 0 || index >= _queue.length) return;
    if (index == _index) {
      if (_queue.length == 1) return stop();
      await next();
    }
    final list = [..._queue]..removeAt(index);
    _queue = List.unmodifiable(list);
    final i = _index;
    if (i != null && index < i) _index = i - 1;
    notifyListeners();
    await _backend?.removeAt(index);
  }

  /// Moves the song at [from] to [to] in the queue (the song playing keeps playing).
  Future<void> move(int from, int to) async {
    if (from == to || from < 0 || from >= _queue.length) return;
    final target = to.clamp(0, _queue.length - 1);
    final playing = current?.id;
    final list = [..._queue];
    list.insert(target, list.removeAt(from));
    _queue = List.unmodifiable(list);
    if (playing != null) _index = list.indexWhere((t) => t.id == playing);
    notifyListeners();
    await _backend?.move(from, target);
  }

  /// Plays the song at [index] of the queue.
  Future<void> jumpTo(int index) async {
    if (index < 0 || index >= _queue.length) return;
    if (index == _index) return toggle();
    await playFrom(_queue, index);
  }

  /// Empties the playlist and hides the floating player (its close button, or another account).
  Future<void> stop() async {
    if (_queue.isEmpty && _index == null) return;
    _queue = const [];
    _index = null;
    _playing = false;
    _loading = false;
    _failed = false;
    videoOpen.value = false;
    notifyListeners();
    await _backend?.stop();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _backend?.dispose();
    position.dispose();
    videoOpen.dispose();
    super.dispose();
  }
}
