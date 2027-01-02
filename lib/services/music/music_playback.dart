import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';

/// What the music pages play, through the app's one [ThemePlayer] (background playback, media
/// notification, floating player). It remembers which [MusicTrack] each queued song is, writes
/// the history, and in radio mode keeps adding random songs before the queue runs out.
class MusicPlayback extends ChangeNotifier {
  MusicPlayback({ThemePlayer? player, MusicLibrary? library, MusicService? service})
      : _playerOverride = player,
        _libraryOverride = library,
        _serviceOverride = service;

  static MusicPlayback instance = MusicPlayback();

  final ThemePlayer? _playerOverride;
  final MusicLibrary? _libraryOverride;
  final MusicService? _serviceOverride;

  ThemePlayer get player => _playerOverride ?? ThemePlayer.instance;
  MusicLibrary get _library => _libraryOverride ?? MusicLibrary.instance;
  MusicService get _service => _serviceOverride ?? MusicService.instance;

  /// Queued songs by their player id.
  final Map<String, MusicTrack> _byPlayerId = {};
  bool _listening = false;
  String? _lastRecorded;

  /// Random songs keep coming (the "random" button).
  bool _radio = false;
  bool get radio => _radio;
  bool _refilling = false;

  /// The music track playing, or null (nothing plays, or an anime page's song plays).
  MusicTrack? get current {
    final id = player.current?.id;
    return id == null ? null : _byPlayerId[id];
  }

  /// The queue as music tracks (songs queued by an anime page are left out).
  List<MusicTrack> get queue => [
        for (final t in player.queue)
          if (_byPlayerId[t.id] case final m?) m,
      ];

  /// The music track of a queued player song.
  MusicTrack? trackOf(ThemeTrack t) => _byPlayerId[t.id];

  bool isPlaying(MusicTrack track) => player.current?.id == track.toThemeTrack().id && player.playing;

  /// Plays [tracks] from [index] (shuffled first when [shuffle]). Stops radio mode.
  Future<void> play(List<MusicTrack> tracks, {int index = 0, bool shuffle = false}) async {
    if (tracks.isEmpty) return;
    _radio = false;
    await _start(tracks, index: index, shuffle: shuffle);
  }

  /// Plays random songs, and keeps adding some while they play ([MusicService.shuffle]).
  Future<void> playRadio({List<String>? types, int? yearFrom, int? yearTo}) async {
    final first = await _service.shuffle(count: 20, types: types, yearFrom: yearFrom, yearTo: yearTo);
    if (first.isEmpty) return;
    await _start(first, index: 0, shuffle: false);
    _radio = true;
    _radioFilter = (types: types, yearFrom: yearFrom, yearTo: yearTo);
    notifyListeners();
  }

  ({List<String>? types, int? yearFrom, int? yearTo})? _radioFilter;

  Future<void> playNext(List<MusicTrack> tracks) async {
    _remember(tracks);
    await player.playNext([for (final t in tracks) t.toThemeTrack()]);
  }

  Future<void> addToQueue(List<MusicTrack> tracks) async {
    _remember(tracks);
    await player.addToQueue([for (final t in tracks) t.toThemeTrack()]);
  }

  Future<void> _start(List<MusicTrack> tracks, {required int index, required bool shuffle}) async {
    _listen();
    final list = [...tracks];
    var start = index.clamp(0, list.length - 1);
    if (shuffle) {
      final first = list.removeAt(start);
      list.shuffle();
      list.insert(0, first);
      start = 0;
    }
    _remember(list);
    if (player.shuffle) await player.toggleShuffle();
    await player.playFrom([for (final t in list) t.toThemeTrack()], start);
    notifyListeners();
  }

  void _remember(List<MusicTrack> tracks) {
    for (final t in tracks) {
      _byPlayerId[t.toThemeTrack().id] = t;
    }
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    player.addListener(_onPlayer);
  }

  void _onPlayer() {
    final playing = current;
    if (playing != null && player.playing && playing.key != _lastRecorded) {
      _lastRecorded = playing.key;
      unawaited(_library.recordPlay(playing).catchError((_) {}));
    }
    if (player.current == null) _radio = false;
    if (_radio) unawaited(_refill());
    notifyListeners();
  }

  Future<void> _refill() async {
    final i = player.queue.indexWhere((t) => t.id == player.current?.id);
    if (_refilling || i < 0 || player.queue.length - i > 3) return;
    _refilling = true;
    try {
      final f = _radioFilter;
      final more = await _service.shuffle(count: 10, types: f?.types, yearFrom: f?.yearFrom, yearTo: f?.yearTo);
      if (_radio && more.isNotEmpty) await addToQueue(more);
    } catch (_) {
      // Radio pauses when AnimeThemes does not answer; the queue plays on.
    } finally {
      _refilling = false;
    }
  }

  @visibleForTesting
  void resetForTest() {
    if (_listening) player.removeListener(_onPlayer);
    _listening = false;
    _byPlayerId.clear();
    _radio = false;
    _lastRecorded = null;
  }
}
