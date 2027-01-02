import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/library/music_library_common.dart';
import 'package:mywatchlist/screens/music/music_routes.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

/// The user's music: Liked songs and History first, then their playlists as a grid.
class MusicPlaylistsScreen extends StatefulWidget {
  const MusicPlaylistsScreen({super.key});

  @override
  State<MusicPlaylistsScreen> createState() => _MusicPlaylistsScreenState();
}

class _MusicPlaylistsScreenState extends State<MusicPlaylistsScreen> with MusicLibraryReloader {
  List<MusicPlaylist>? _playlists;
  int? _liked;
  int? _history;

  @override
  Future<void> reload() => latest(
        () async => (
          playlists: await library.playlists(),
          liked: (await library.liked()).length,
          history: (await library.history()).length,
        ),
        (v) {
          _playlists = v.playlists;
          _liked = v.liked;
          _history = v.history;
        },
      );

  Future<void> _create() async {
    final name = await askMusicPlaylistName(context);
    if (name == null) return;
    await library.createPlaylist(name);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final playlists = _playlists;
    return Scaffold(
      appBar: AppBar(title: Text(s.Ml_Library)),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => unawaited(_create()),
        icon: const Icon(Icons.add_rounded),
        label: Text(s.Music_New_Playlist),
      ),
      body: playlists == null
          ? const Center(child: CircularProgressIndicator())
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    children: [
                      _PinnedTile(
                        icon: Icons.favorite_rounded,
                        title: s.Ml_Liked,
                        count: _liked ?? 0,
                        onTap: () => unawaited(MusicRoutes.liked(context)),
                      ),
                      _PinnedTile(
                        icon: Icons.history_rounded,
                        tertiary: true,
                        title: s.History,
                        count: _history ?? 0,
                        onTap: () => unawaited(MusicRoutes.history(context)),
                      ),
                    ],
                  ),
                ),
                SliverToBoxAdapter(child: MusicSectionTitle(title: s.Ml_Playlists)),
                if (playlists.isEmpty)
                  SliverToBoxAdapter(
                    child: MusicLibraryEmpty(icon: Icons.queue_music_rounded, text: s.Ml_No_Playlists),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, musicLibraryBottomPadding),
                    sliver: SliverGrid(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.74,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, i) => _PlaylistCard(playlist: playlists[i]),
                        childCount: playlists.length,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _PinnedTile extends StatelessWidget {
  const _PinnedTile({
    required this.icon,
    required this.title,
    required this.count,
    required this.onTap,
    this.tertiary = false,
  });

  final IconData icon;
  final String title;
  final int count;
  final VoidCallback onTap;
  final bool tertiary;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        leading: MusicLibraryIcon(icon: icon, size: 52, tertiary: tertiary),
        title: Text(title),
        subtitle: Text(S.current.Music_Track_Count(count)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      );
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({required this.playlist});

  final MusicPlaylist playlist;

  Future<void> _menu(BuildContext context) async {
    final s = S.current;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: MusicPlaylistCover(covers: playlist.covers, size: 48, radius: 6),
            title: Text(playlist.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(s.Music_Track_Count(playlist.count)),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: Text(s.Ml_Rename),
            onTap: () => Navigator.of(sheet).pop('rename'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded),
            title: Text(s.Delete),
            onTap: () => Navigator.of(sheet).pop('delete'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case 'rename':
        await renameMusicPlaylist(context, playlist);
      case 'delete':
        await deleteMusicPlaylist(context, playlist);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => unawaited(MusicRoutes.playlist(context, playlist.id)),
      onLongPress: () => unawaited(_menu(context)),
      child: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MusicPlaylistCover(covers: playlist.covers, size: box.maxWidth),
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4, top: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(playlist.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                        Text(S.current.Music_Track_Count(playlist.count),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.more_vert_rounded),
                  tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                  onPressed: () => unawaited(_menu(context)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
