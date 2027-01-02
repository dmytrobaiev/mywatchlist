import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/home/music_seasons.dart';
import 'package:mywatchlist/screens/music/music_routes.dart';
import 'package:mywatchlist/screens/music/pages/music_page_parts.dart' show musicFormatName;
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

/// Which songs of the season the list shows.
enum _Filter { all, openings, endings }

/// Every opening and ending of a season's anime, anime by anime, with a year and season
/// picker. [year] / [season] null = the current season.
class MusicSeasonScreen extends StatefulWidget {
  const MusicSeasonScreen({super.key, this.year, this.season});

  final int? year;
  final String? season;

  @override
  State<MusicSeasonScreen> createState() => _MusicSeasonScreenState();
}

class _MusicSeasonScreenState extends State<MusicSeasonScreen> {
  late MusicSeasonId _id;
  MusicSeason? _data;
  bool _failed = false;
  _Filter _filter = _Filter.all;

  /// Bumped on every load: a late answer for a season no longer picked is dropped.
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    final now = MusicSeasonId.of(DateTime.now());
    final season = widget.season?.toUpperCase();
    _id = MusicSeasonId(
      widget.year ?? now.year,
      MusicSeasonId.all.contains(season) ? season! : now.season,
    );
    unawaited(_load());
  }

  Future<void> _load() async {
    final seq = ++_seq;
    final id = _id;
    setState(() {
      _data = null;
      _failed = false;
    });
    try {
      final data = await MusicService.instance.season(id.year, id.season);
      if (!mounted || seq != _seq) return;
      setState(() => _data = data);
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() => _failed = true);
    }
  }

  void _pick(MusicSeasonId id) {
    if (id == _id) return;
    _id = id;
    unawaited(_load());
  }

  bool _keep(MusicTrack t) => switch (_filter) {
        _Filter.all => true,
        _Filter.openings => t.theme.type == 'OP',
        _Filter.endings => t.theme.type == 'ED',
      };

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: Text(_id.label)),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _SeasonPicker(value: _id, onChanged: _pick)),
          if (_failed)
            SliverFillRemaining(hasScrollBody: false, child: MusicLoadError(onRetry: _load))
          else if (data == null)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else ..._content(context, s, data),
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context, S s, MusicSeason data) {
    final theme = Theme.of(context);
    final entries = [
      for (final e in data.entries)
        if (e.tracks.where(_keep).toList() case final tracks when tracks.isNotEmpty)
          (anime: e.anime, tracks: tracks),
    ];
    final tracks = [for (final e in entries) ...e.tracks];
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
          child: Text(s.Music_Track_Count(tracks.length),
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ),
      ),
      SliverToBoxAdapter(child: MusicPlayButtons(tracks: tracks)),
      SliverToBoxAdapter(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final (f, label) in [
                (_Filter.all, s.All),
                (_Filter.openings, s.Mh_Openings),
                (_Filter.endings, s.Mh_Endings),
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: _filter == f,
                    onSelected: (_) => setState(() => _filter = f),
                  ),
                ),
            ],
          ),
        ),
      ),
      if (entries.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(s.Mh_Season_Empty, textAlign: TextAlign.center),
            ),
          ),
        )
      else
        SliverList.list(
          children: [
            for (final e in entries) ...[
              _AnimeHeader(anime: e.anime),
              for (final t in e.tracks) MusicTrackTile(track: t, tracks: tracks, showAnime: false),
            ],
          ],
        ),
    ];
  }
}

/// The anime a group of songs belongs to: tapping it opens the anime's songs.
class _AnimeHeader extends StatelessWidget {
  const _AnimeHeader({required this.anime});
  final MusicAnime anime;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final format = musicFormatName(anime.format) ?? '';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ListTile(
        leading: MusicCover(url: anime.cover, size: 56, radius: 8, icon: Icons.album_outlined),
        title: Text(anime.title,
            maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
        subtitle: format.isEmpty ? null : Text(format),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => unawaited(MusicRoutes.anime(context, slug: anime.slug, title: anime.title)),
      ),
    );
  }
}

/// The year menu and the four seasons.
class _SeasonPicker extends StatelessWidget {
  const _SeasonPicker({required this.value, required this.onChanged});

  final MusicSeasonId value;
  final ValueChanged<MusicSeasonId> onChanged;

  @override
  Widget build(BuildContext context) {
    final years = MusicSeasonId.years(DateTime.now());
    if (!years.contains(value.year)) years.insert(0, value.year);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          DropdownButton<int>(
            key: const ValueKey('music-season-year'),
            value: value.year,
            underline: const SizedBox.shrink(),
            borderRadius: BorderRadius.circular(12),
            menuMaxHeight: 360,
            items: [for (final y in years) DropdownMenuItem(value: y, child: Text('$y'))],
            onChanged: (y) {
              if (y != null) onChanged(MusicSeasonId(y, value.season));
            },
          ),
          const SizedBox(width: 12),
          for (final season in MusicSeasonId.all)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                label: Text(MusicSeasonId.seasonName(season)),
                selected: value.season == season,
                onSelected: (_) => onChanged(MusicSeasonId(value.year, season)),
              ),
            ),
        ],
      ),
    );
  }
}
