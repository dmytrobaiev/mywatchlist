import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/library/music_library_common.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

/// One playlist: its picture, Play / Shuffle, and its songs, which the user drags to reorder.
/// Closes itself when the playlist is gone.
class MusicPlaylistScreen extends StatefulWidget {
  const MusicPlaylistScreen({super.key, required this.id});

  final int id;

  @override
  State<MusicPlaylistScreen> createState() => _MusicPlaylistScreenState();
}

class _MusicPlaylistScreenState extends State<MusicPlaylistScreen> with MusicLibraryReloader {
  MusicPlaylist? _playlist;
  List<MusicTrack>? _tracks;
  bool _closing = false;

  @override
  Future<void> reload() => latest(
        () async => (playlist: await library.playlist(widget.id), tracks: await library.playlistTracks(widget.id)),
        (v) {
          _playlist = v.playlist;
          _tracks = v.tracks;
          if (v.playlist == null) _close();
        },
      );

  void _close() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  void _reorder(int from, int to) {
    final tracks = _tracks;
    if (tracks == null) return;
    if (to > from) to -= 1;
    if (to == from) return;
    setState(() => tracks.insert(to, tracks.removeAt(from)));
    unawaited(library.movePlaylistItem(widget.id, from, to));
  }

  Future<void> _remove(MusicTrack track) async {
    final tracks = _tracks;
    final playlist = _playlist;
    if (tracks == null || playlist == null) return;
    final at = tracks.indexWhere((t) => t.key == track.key);
    if (at < 0) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => tracks.removeAt(at));
    await library.removeFromPlaylist(widget.id, track.key);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(SnackBar(
      content: Text(S.current.Ml_Removed_From(playlist.name)),
      action: SnackBarAction(
        label: S.current.Ml_Undo,
        onPressed: () => unawaited(_putBack(track, at)),
      ),
    ));
  }

  Future<void> _putBack(MusicTrack track, int at) async {
    final added = await library.addToPlaylist(widget.id, [track]);
    if (added == 0) return;
    final count = (await library.playlistTracks(widget.id)).length;
    if (at < count - 1) await library.movePlaylistItem(widget.id, count - 1, at);
  }

  Future<void> _menu(String action) async {
    final playlist = _playlist;
    if (playlist == null) return;
    switch (action) {
      case 'rename':
        await renameMusicPlaylist(context, playlist);
      case 'delete':
        final deleted = await deleteMusicPlaylist(context, playlist, before: () => _closing = true);
        if (deleted && mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final playlist = _playlist;
    final tracks = _tracks;
    return Scaffold(
      appBar: AppBar(
        title: Text(playlist?.name ?? ''),
        actions: [
          if (playlist != null)
            PopupMenuButton<String>(
              onSelected: (a) => unawaited(_menu(a)),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'rename',
                  child: ListTile(
                    leading: const Icon(Icons.edit_outlined),
                    title: Text(s.Ml_Rename),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    leading: const Icon(Icons.delete_outline_rounded),
                    title: Text(s.Delete),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
        ],
      ),
      body: playlist == null || tracks == null
          ? const Center(child: CircularProgressIndicator())
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: _Header(playlist: playlist, tracks: tracks)),
                if (tracks.isEmpty)
                  SliverToBoxAdapter(
                    child: MusicLibraryEmpty(icon: Icons.playlist_add_rounded, text: s.Ml_Playlist_Empty),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: musicLibraryBottomPadding),
                    sliver: SliverReorderableList(
                      itemCount: tracks.length,
                      onReorder: _reorder,
                      itemBuilder: (context, i) {
                        final t = tracks[i];
                        return Material(
                          key: ValueKey(t.key),
                          type: MaterialType.transparency,
                          child: MusicTrackTile(
                            track: t,
                            tracks: tracks,
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.more_vert_rounded),
                                  tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                                  onPressed: () => unawaited(showMusicTrackActions(context, t, extra: [
                                    MusicTrackAction(
                                      icon: Icons.playlist_remove_rounded,
                                      label: s.Ml_Remove_From_Playlist,
                                      onTap: () => unawaited(_remove(t)),
                                    ),
                                  ])),
                                ),
                                ReorderableDragStartListener(
                                  index: i,
                                  child: Padding(
                                    padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
                                    child: Icon(Icons.drag_handle_rounded,
                                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.playlist, required this.tracks});

  final MusicPlaylist playlist;
  final List<MusicTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        const SizedBox(height: 8),
        MusicPlaylistCover(covers: playlist.covers, size: 168),
        const SizedBox(height: 12),
        Text(
          S.current.Music_Track_Count(tracks.length),
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        MusicPlayButtons(tracks: tracks),
      ],
    );
  }
}
