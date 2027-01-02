import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/home/music_home_cards.dart';
import 'package:mywatchlist/screens/music/music_routes.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

/// What a music search found: songs, anime, artists, franchises.
class MusicSearchResults extends StatelessWidget {
  const MusicSearchResults({super.key, required this.result});

  final MusicSearchResult result;

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final r = result;
    if (r.isEmpty) {
      final scheme = Theme.of(context).colorScheme;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.search_off_rounded, size: 48, color: scheme.outline),
              const SizedBox(height: 12),
              Text(s.Mh_No_Results, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        if (r.artists.isNotEmpty) ...[
          MusicSectionTitle(title: s.Mh_Artists),
          MusicCardRow(
            height: musicCardSize + 36,
            children: [
              for (final a in r.artists)
                MusicCard(
                  title: a.name,
                  cover: a.image,
                  icon: Icons.person_rounded,
                  round: true,
                  onTap: () => unawaited(MusicRoutes.artist(context, a.slug, name: a.name)),
                ),
            ],
          ),
        ],
        if (r.anime.isNotEmpty) ...[
          MusicSectionTitle(title: s.Mh_Anime),
          MusicCardRow(children: [
            for (final a in r.anime)
              MusicCard(
                title: a.title,
                subtitle: [
                  if (a.year != null) '${a.year}',
                  if (r.animeTracks[a.slug] case final t? when t.isNotEmpty) s.Music_Track_Count(t.length),
                ].join(' · '),
                cover: a.cover,
                icon: Icons.album_outlined,
                onTap: () => unawaited(MusicRoutes.anime(context, slug: a.slug, title: a.title)),
              ),
          ]),
        ],
        // Songs after the compact rows: an artist or an anime searched by name is then on
        // screen at once, above a long song list.
        if (r.tracks.isNotEmpty) ...[
          MusicSectionTitle(title: s.Mh_Songs),
          for (final t in r.tracks) MusicTrackTile(track: t, tracks: r.tracks),
        ],
        if (r.series.isNotEmpty) ...[
          MusicSectionTitle(title: s.Mh_Franchises),
          for (final f in r.series)
            ListTile(
              leading: const Icon(Icons.collections_bookmark_outlined),
              title: Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => unawaited(MusicRoutes.series(context, f.slug, title: f.title)),
            ),
        ],
      ],
    );
  }
}
