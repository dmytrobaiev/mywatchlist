import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/pages/music_page_parts.dart' show MusicCoverMosaic;
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

// What the library pages (playlists, a playlist, liked songs, history) share.

/// Room under every list for the app's floating player.
const double musicLibraryBottomPadding = 96;

/// Reloads a library page whenever [MusicLibrary] changes. The state implements [reload];
/// [latest] drops answers that came back after a newer load started.
mixin MusicLibraryReloader<T extends StatefulWidget> on State<T> {
  late final MusicLibrary library = MusicLibrary.instance;
  int _generation = 0;

  /// Reads the page's data again and sets it.
  Future<void> reload();

  @override
  void initState() {
    super.initState();
    library.addListener(_changed);
    unawaited(reload());
  }

  @override
  void dispose() {
    library.removeListener(_changed);
    super.dispose();
  }

  void _changed() => unawaited(reload());

  /// Whether the last load failed (see [loadingOrFailed]).
  bool loadFailed = false;

  /// Runs [read]; calls [apply] with its answer unless the page is gone or a newer load began.
  Future<void> latest<R>(Future<R> Function() read, void Function(R value) apply) async {
    final generation = ++_generation;
    final R value;
    try {
      value = await read();
    } catch (e) {
      if (kDebugMode) debugPrint('Music library read failed: $e');
      if (mounted && generation == _generation) setState(() => loadFailed = true);
      return;
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      loadFailed = false;
      apply(value);
    });
  }

  /// What a page shows before its data: a spinner, or a message once the load failed.
  Widget loadingOrFailed() => loadFailed
      ? MusicLibraryEmpty(icon: Icons.error_outline_rounded, text: S.current.Music_Library_Failed)
      : const Center(child: CircularProgressIndicator());
}

/// A playlist's picture: the first cover alone, or a 2×2 mosaic of the first four.
class MusicPlaylistCover extends StatelessWidget {
  const MusicPlaylistCover({super.key, required this.covers, this.size = 160, this.radius = 12});

  final List<String> covers;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) => MusicCoverMosaic(
        covers: covers,
        size: size,
        radius: radius,
        icon: Icons.queue_music_rounded,
      );
}

/// A square picture with an icon on the primary colors (Liked songs, History).
class MusicLibraryIcon extends StatelessWidget {
  const MusicLibraryIcon({super.key, required this.icon, this.size = 56, this.tertiary = false});

  final IconData icon;
  final double size;
  final bool tertiary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tertiary ? scheme.tertiaryContainer : scheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon,
          size: size * 0.5, color: tertiary ? scheme.onTertiaryContainer : scheme.onPrimaryContainer),
    );
  }
}

/// A page's message when it has nothing to show.
class MusicLibraryEmpty extends StatelessWidget {
  const MusicLibraryEmpty({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 32, 32, musicLibraryBottomPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
          ],
        ),
      ),
    );
  }
}

/// Asks "[title]" with Cancel / [action]; true when confirmed.
Future<bool> confirmMusicAction(BuildContext context, {required String title, required String action}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(S.current.Cancel)),
        FilledButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(action)),
      ],
    ),
  );
  return ok ?? false;
}

/// Renames playlist [p] after asking its new name.
Future<void> renameMusicPlaylist(BuildContext context, MusicPlaylist p) async {
  final name = await askMusicPlaylistName(context, initial: p.name);
  if (name == null || name == p.name) return;
  await MusicLibrary.instance.renamePlaylist(p.id, name);
}

/// Deletes playlist [p] once confirmed; true when deleted.
Future<bool> deleteMusicPlaylist(BuildContext context, MusicPlaylist p, {VoidCallback? before}) async {
  final s = S.current;
  final ok = await confirmMusicAction(context, title: s.Ml_Delete_Playlist(p.name), action: s.Delete);
  if (!ok) return false;
  before?.call();
  await MusicLibrary.instance.deletePlaylist(p.id);
  return true;
}

/// Play / Shuffle, then [tracks] (a library page's body).
class MusicLibraryTrackList extends StatelessWidget {
  const MusicLibraryTrackList({super.key, required this.tracks});

  final List<MusicTrack> tracks;

  @override
  Widget build(BuildContext context) => ListView.builder(
        padding: const EdgeInsets.only(bottom: musicLibraryBottomPadding),
        itemCount: tracks.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return MusicPlayButtons(tracks: tracks);
          }
          final t = tracks[i - 1];
          return MusicTrackTile(key: ValueKey(t.key), track: t, tracks: tracks);
        },
      );
}
