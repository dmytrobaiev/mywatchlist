import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/music_routes.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_playback.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

// The pieces every music page shares (music foundation; frozen: a unit needing a change
// reports it). Pages, rows and sheets are built from these.

/// A song's or an anime's square picture, with a note icon when there is none.
class MusicCover extends StatelessWidget {
  const MusicCover({super.key, required this.url, this.size = 52, this.radius = 8, this.icon});

  final String? url;
  final double size;
  final double radius;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon ?? Icons.music_note_rounded, size: size * 0.45, color: scheme.onSurfaceVariant),
    );
    final u = url;
    if (u == null || u.isEmpty) return fallback;
    return AppImage(
      url: u,
      width: size,
      height: size,
      borderRadius: BorderRadius.circular(radius),
      errorWidget: (_) => fallback,
      placeholder: (_) => fallback,
    );
  }
}

/// "OP1", "ED2" as a small tag.
class MusicTypeTag extends StatelessWidget {
  const MusicTypeTag({super.key, required this.track});
  final MusicTrack track;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final opening = track.theme.isOpening;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: opening ? scheme.primaryContainer : scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        track.theme.slug,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: opening ? scheme.onPrimaryContainer : scheme.onTertiaryContainer,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

/// One song in a list: cover, title, artist · anime, the OP/ED tag, and its menu. Tapping it
/// plays [tracks] from it ([tracks] is the list it belongs to, so the queue is that list).
class MusicTrackTile extends StatelessWidget {
  const MusicTrackTile({
    super.key,
    required this.track,
    required this.tracks,
    this.showAnime = true,
    this.leadingNumber,
    this.extraActions = const [],
    this.onTap,
    this.trailing,
  });

  final MusicTrack track;
  final List<MusicTrack> tracks;

  /// "LiSA · Kimetsu no Yaiba" (false on an anime's own page: "LiSA").
  final bool showAnime;

  /// A number instead of the cover (a ranking).
  final int? leadingNumber;

  /// Actions added to the song's menu (a playlist adds "Remove from this playlist").
  final List<MusicTrackAction> extraActions;

  /// Replaces playing [tracks] from it.
  final VoidCallback? onTap;

  /// Replaces the menu button (a drag handle in a reorderable list).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final playback = MusicPlayback.instance;
    return ListenableBuilder(
      listenable: playback.player,
      builder: (context, _) {
        final current = playback.player.current?.id == track.toThemeTrack().id;
        final artist = track.theme.artists.isNotEmpty ? track.theme.artistLine : null;
        final subtitle = [
          if (artist != null) artist,
          if (showAnime || artist == null) track.anime.title,
        ].join(' · ');
        return ListTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 4),
          leading: leadingNumber != null
              ? SizedBox(
                  width: 32,
                  child: Center(child: Text('$leadingNumber', style: theme.textTheme.titleMedium)),
                )
              : MusicCover(url: track.cover, size: 48, radius: 6),
          title: Row(
            children: [
              if (current)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: Icon(Icons.graphic_eq_rounded, size: 18, color: theme.colorScheme.primary),
                ),
              Expanded(
                child: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: current ? TextStyle(color: theme.colorScheme.primary) : null,
                ),
              ),
            ],
          ),
          subtitle: Row(
            children: [
              MusicTypeTag(track: track),
              const SizedBox(width: 6),
              Expanded(child: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          ),
          trailing: trailing ??
              IconButton(
                icon: const Icon(Icons.more_vert_rounded),
                tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                onPressed: () => showMusicTrackActions(context, track, extra: extraActions),
              ),
          onTap: onTap ??
              () {
                final i = tracks.indexOf(track);
                unawaited(MusicPlayback.instance.play(tracks, index: i < 0 ? 0 : i));
              },
        );
      },
    );
  }
}

/// An extra entry of a song's menu.
@immutable
class MusicTrackAction {
  const MusicTrackAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// The song's menu: play next, add to the queue, add to a playlist, like, its anime's songs,
/// its artists, the anime's page on the active tracker, then [extra].
Future<void> showMusicTrackActions(BuildContext context, MusicTrack track,
    {List<MusicTrackAction> extra = const []}) async {
  final s = S.current;
  final library = MusicLibrary.instance;
  await library.ensureLoaded();
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheet) {
      Widget item(IconData icon, String label, VoidCallback onTap) => ListTile(
            leading: Icon(icon),
            title: Text(label),
            onTap: () {
              Navigator.of(sheet).pop();
              onTap();
            },
          );
      final liked = library.isLiked(track.key);
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: MusicCover(url: track.cover, size: 48, radius: 6),
              title: Text(track.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('${track.theme.slug} · ${track.anime.title}',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const Divider(height: 1),
            item(Icons.playlist_play_rounded, s.Music_Play_Next,
                () => unawaited(MusicPlayback.instance.playNext([track]))),
            item(Icons.queue_music_rounded, s.Music_Add_Queue, () {
              unawaited(MusicPlayback.instance.addToQueue([track]));
              messenger?.showSnackBar(SnackBar(content: Text(s.Music_Added_Queue)));
            }),
            item(Icons.playlist_add_rounded, s.Music_Add_Playlist,
                () => unawaited(showAddToPlaylistSheet(context, [track]))),
            item(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                liked ? s.Music_Unlike : s.Music_Like, () => unawaited(library.toggleLike(track))),
            item(Icons.album_outlined, s.Music_Go_Anime,
                () => unawaited(MusicRoutes.anime(context, slug: track.anime.slug, title: track.anime.title))),
            for (final p in track.performers)
              item(Icons.person_outline_rounded, s.Music_Go_Artist(p.name),
                  () => unawaited(MusicRoutes.artist(context, p.slug, name: p.name))),
            if (track.anime.malId != null || track.anime.anilistId != null || track.anime.kitsuId != null)
              item(Icons.open_in_new_rounded, s.Music_Open_Title, () => unawaited(openMusicAnimeOnTracker(context, track.anime))),
            for (final a in extra) item(a.icon, a.label, a.onTap),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// Opens [anime]'s page on the active tracker (false when that tracker has no id for it).
Future<bool> openMusicAnimeOnTracker(BuildContext context, MusicAnime anime) =>
    AppRoutes.openTrackerAnime(context,
        malId: anime.malId, anilistId: anime.anilistId, kitsuId: anime.kitsuId);

/// Picks a playlist for [tracks] (or makes a new one) and adds them; says where they went.
Future<void> showAddToPlaylistSheet(BuildContext context, List<MusicTrack> tracks) async {
  if (tracks.isEmpty) return;
  final s = S.current;
  final library = MusicLibrary.instance;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final lists = await library.playlists();
  if (!context.mounted) return;
  final picked = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheet) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.add_rounded),
            title: Text(s.Music_New_Playlist),
            onTap: () => Navigator.of(sheet).pop('new'),
          ),
          for (final p in lists)
            ListTile(
              leading: MusicCover(url: p.covers.firstOrNull, size: 44, radius: 6, icon: Icons.queue_music_rounded),
              title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(s.Music_Track_Count(p.count)),
              onTap: () => Navigator.of(sheet).pop(p),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  if (picked == 'new') {
    final name = await askMusicPlaylistName(context);
    if (name == null) return;
    await library.createPlaylist(name, tracks: tracks);
    messenger?.showSnackBar(SnackBar(content: Text(s.Music_Added_To(name))));
    return;
  }
  if (picked is MusicPlaylist) {
    final added = await library.addToPlaylist(picked.id, tracks);
    messenger?.showSnackBar(SnackBar(
        content: Text(added == 0 ? s.Music_Already_In(picked.name) : s.Music_Added_To(picked.name))));
  }
}

/// Asks for a playlist's name ([initial] to rename); null when cancelled or empty.
Future<String?> askMusicPlaylistName(BuildContext context, {String? initial}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _PlaylistNameDialog(initial: initial),
  );
  final trimmed = name?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// The name dialog owns its text controller: it is disposed with the dialog, after its closing
/// animation (disposing it when [showDialog] returns breaks the field while it fades out).
class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({this.initial});
  final String? initial;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final rename = widget.initial != null;
    return AlertDialog(
      title: Text(rename ? s.Music_Playlist_Name : s.Music_New_Playlist),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: s.Music_Playlist_Name),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(s.Cancel)),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(rename ? s.Save : s.Music_Create),
        ),
      ],
    );
  }
}

/// "Play" and "Shuffle" for a list of songs (a page's header).
class MusicPlayButtons extends StatelessWidget {
  const MusicPlayButtons({super.key, required this.tracks, this.onAddToPlaylist = true});

  final List<MusicTrack> tracks;

  /// Shows "Add to playlist" for the whole list.
  final bool onAddToPlaylist;

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final empty = tracks.isEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: empty ? null : () => unawaited(MusicPlayback.instance.play(tracks)),
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(s.Music_Play),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton.tonalIcon(
              onPressed: empty
                  ? null
                  : () => unawaited(MusicPlayback.instance
                      .play(tracks, index: DateTime.now().microsecond % tracks.length, shuffle: true)),
              icon: const Icon(Icons.shuffle_rounded),
              label: Text(s.Music_Shuffle),
            ),
          ),
          if (onAddToPlaylist) ...[
            const SizedBox(width: 4),
            IconButton(
              tooltip: s.Music_Add_Playlist,
              onPressed: empty ? null : () => unawaited(showAddToPlaylistSheet(context, tracks)),
              icon: const Icon(Icons.playlist_add_rounded),
            ),
          ],
        ],
      ),
    );
  }
}

/// AnimeThemes did not answer: the message and "Try again".
class MusicLoadError extends StatelessWidget {
  const MusicLoadError({super.key, required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 40, color: Theme.of(context).colorScheme.outline),
              const SizedBox(height: 12),
              Text(S.current.Music_Load_Error, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: onRetry, child: Text(S.current.Music_Try_Again)),
            ],
          ),
        ),
      );
}

/// A section title of a music page, with an optional arrow to its full page.
class MusicSectionTitle extends StatelessWidget {
  const MusicSectionTitle({super.key, required this.title, this.onMore});
  final String title;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 20, 4, 6),
        child: Row(
          children: [
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
            if (onMore != null)
              IconButton(
                onPressed: onMore,
                icon: const Icon(Icons.arrow_forward_rounded),
                tooltip: title,
              ),
          ],
        ),
      );
}
