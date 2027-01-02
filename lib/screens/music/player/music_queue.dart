import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_playback.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

/// "Up next": the songs of [player]'s queue after the one playing (from [start]). A tap plays
/// one ([onJump]), the handle drags it to another place, a swipe or its menu takes it out.
/// Songs queued by an anime page have no music track: they show their [ThemeTrack].
class MusicQueueSliver extends StatelessWidget {
  const MusicQueueSliver({
    super.key,
    required this.player,
    required this.playback,
    required this.start,
    required this.onJump,
  });

  final ThemePlayer player;
  final MusicPlayback playback;

  /// Index in the queue of the first song shown.
  final int start;
  final ValueChanged<int> onJump;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final queue = player.queue;
    final count = queue.length - start;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(S.current.Mn_Up_Next,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ),
        SliverReorderableList(
          itemCount: count,
          onReorder: (from, to) {
            // The list's "to" counts the song being moved; the player's does not.
            final target = to > from ? to - 1 : to;
            unawaited(player.move(start + from, start + target));
          },
          proxyDecorator: (child, _, __) => Material(
            elevation: 6,
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(12),
            child: child,
          ),
          itemBuilder: (context, i) {
            final track = queue[start + i];
            return _QueueTile(
              key: ValueKey(track.id),
              index: i,
              track: track,
              music: playback.trackOf(track),
              onTap: () => onJump(start + i),
              onRemove: () => unawaited(player.removeAt(start + i)),
            );
          },
        ),
      ],
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    super.key,
    required this.index,
    required this.track,
    required this.music,
    required this.onTap,
    required this.onRemove,
  });

  final int index;
  final ThemeTrack track;
  final MusicTrack? music;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  Future<void> _menu(BuildContext context) async {
    final s = S.current;
    final remove = MusicTrackAction(
        icon: Icons.remove_circle_outline_rounded, label: s.Mn_Remove_Queue, onTap: onRemove);
    final m = music;
    if (m != null) return showMusicTrackActions(context, m, extra: [remove]);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        child: ListTile(
          leading: Icon(remove.icon),
          title: Text(remove.label),
          onTap: () {
            Navigator.of(sheet).pop();
            onRemove();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final scheme = Theme.of(context).colorScheme;
    final m = music;
    final subtitle = m == null
        ? track.subtitle
        : [if (m.theme.artists.isNotEmpty) m.theme.artistLine, m.anime.title].join(' · ');
    return Dismissible(
      key: ValueKey('dismiss ${track.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onRemove(),
      background: Container(
        color: scheme.errorContainer,
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 24),
        child: Icon(Icons.delete_outline_rounded, color: scheme.onErrorContainer),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 24, end: 8),
          leading: MusicCover(url: m?.cover ?? track.cover, size: 48, radius: 6),
          title: Text(m?.title ?? track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: onTap,
          onLongPress: () => unawaited(_menu(context)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: s.Mn_Song_Menu,
                icon: const Icon(Icons.more_vert_rounded),
                onPressed: () => unawaited(_menu(context)),
              ),
              ReorderableDragStartListener(
                index: index,
                child: Semantics(
                  label: s.Mn_Reorder,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.drag_handle_rounded, color: scheme.onSurfaceVariant),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
