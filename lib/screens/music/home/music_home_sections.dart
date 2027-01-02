import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/home/music_home_cards.dart';
import 'package:mywatchlist/screens/music/home/music_seasons.dart';
import 'package:mywatchlist/screens/music/music_routes.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_playback.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

// The sections of the music home without a search: quick actions, the user's library, the
// songs of their list, AnimeThemes' popular songs and the seasons.

/// Starts a radio, and says so when AnimeThemes does not answer.
Future<void> _radio(BuildContext context, {List<String>? types, int? yearFrom, int? yearTo}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await MusicPlayback.instance.playRadio(types: types, yearFrom: yearFrom, yearTo: yearTo);
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(S.current.Music_Load_Error)));
  }
}

/// Plays [tracks] shuffled from a random song.
void _shuffleAll(List<MusicTrack> tracks) {
  if (tracks.isEmpty) return;
  unawaited(MusicPlayback.instance
      .play(tracks, index: DateTime.now().microsecond % tracks.length, shuffle: true));
}

/// Random songs, random openings / endings, this season, another season.
class MusicQuickActions extends StatefulWidget {
  const MusicQuickActions({super.key});

  @override
  State<MusicQuickActions> createState() => _MusicQuickActionsState();
}

class _MusicQuickActionsState extends State<MusicQuickActions> {
  /// The radio being started (its spinner shows).
  String? _busy;

  Future<void> _start(String id, {List<String>? types}) async {
    if (_busy != null) return;
    setState(() => _busy = id);
    await _radio(context, types: types);
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    Widget tile(String id, IconData icon, String label, VoidCallback onTap, {bool primary = false}) =>
        _ActionTile(
          key: ValueKey('music-action-$id'),
          icon: icon,
          label: label,
          busy: _busy == id,
          primary: primary,
          onTap: onTap,
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: LayoutBuilder(builder: (context, box) {
        final half = (box.maxWidth - 8) / 2;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SizedBox(
              width: box.maxWidth,
              child: tile('random', Icons.shuffle_rounded, s.Mh_Random, () => unawaited(_start('random')),
                  primary: true),
            ),
            SizedBox(
              width: half,
              child: tile('op', Icons.play_circle_outline_rounded, s.Mh_Random_Openings,
                  () => unawaited(_start('op', types: const ['OP']))),
            ),
            SizedBox(
              width: half,
              child: tile('ed', Icons.nightlight_outlined, s.Mh_Random_Endings,
                  () => unawaited(_start('ed', types: const ['ED']))),
            ),
            SizedBox(
              width: half,
              child: tile('season', Icons.calendar_today_rounded, s.Mh_This_Season,
                  () => unawaited(MusicRoutes.season(context))),
            ),
            SizedBox(
              width: half,
              child: tile('pick', Icons.date_range_rounded, s.Mh_Pick_Season,
                  () => unawaited(_pickSeason(context))),
            ),
          ],
        );
      }),
    );
  }
}

/// Asks for a year and a season, then opens it.
Future<void> _pickSeason(BuildContext context) async {
  final picked = await showModalBottomSheet<MusicSeasonId>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const _SeasonPickerSheet(),
  );
  if (picked == null || !context.mounted) return;
  await MusicRoutes.season(context, year: picked.year, season: picked.season);
}

class _SeasonPickerSheet extends StatefulWidget {
  const _SeasonPickerSheet();

  @override
  State<_SeasonPickerSheet> createState() => _SeasonPickerSheetState();
}

class _SeasonPickerSheetState extends State<_SeasonPickerSheet> {
  late MusicSeasonId _id = MusicSeasonId.of(DateTime.now());
  final List<int> _years = MusicSeasonId.years(DateTime.now());
  late final FixedExtentScrollController _wheel =
      FixedExtentScrollController(initialItem: _years.indexOf(_id.year));

  @override
  void dispose() {
    _wheel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final years = _years;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s.Mh_Pick_Season, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final season in MusicSeasonId.all)
                ChoiceChip(
                  label: Text(MusicSeasonId.seasonName(season)),
                  selected: _id.season == season,
                  onSelected: (_) => setState(() => _id = MusicSeasonId(_id.year, season)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 180,
            child: ListWheelScrollView.useDelegate(
              itemExtent: 40,
              controller: _wheel,
              physics: const FixedExtentScrollPhysics(),
              onSelectedItemChanged: (i) => setState(() => _id = MusicSeasonId(years[i], _id.season)),
              childDelegate: ListWheelChildBuilderDelegate(
                childCount: years.length,
                builder: (context, i) => Center(
                  child: Text(
                    '${years[i]}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: years[i] == _id.year ? Theme.of(context).colorScheme.primary : null,
                          fontWeight: years[i] == _id.year ? FontWeight.w700 : null,
                        ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(_id),
            icon: const Icon(Icons.queue_music_rounded),
            label: Text(_id.label),
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.busy = false,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool busy;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = primary ? scheme.onPrimaryContainer : scheme.onSurface;
    return Material(
      color: primary ? scheme.primaryContainer : scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: primary ? 18 : 14),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 24,
                child: busy
                    ? Padding(
                        padding: const EdgeInsets.all(2),
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: fg),
                      )
                    : Icon(icon, color: primary ? fg : scheme.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: (primary ? Theme.of(context).textTheme.titleMedium : Theme.of(context).textTheme.labelLarge)
                      ?.copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Recently played" and "Your playlists", redrawn whenever the library changes.
class MusicLibrarySections extends StatefulWidget {
  const MusicLibrarySections({super.key});

  @override
  State<MusicLibrarySections> createState() => _MusicLibrarySectionsState();
}

class _MusicLibrarySectionsState extends State<MusicLibrarySections> {
  late final MusicLibrary _library = MusicLibrary.instance;
  List<MusicTrack> _recent = const [];
  List<MusicPlaylist> _playlists = const [];
  int _liked = 0;
  bool _loaded = false;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _library.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    _library.removeListener(_reload);
    super.dispose();
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    final seq = ++_seq;
    try {
      final recent = await _library.history(limit: 20);
      final playlists = await _library.playlists();
      final liked = await _library.liked();
      if (!mounted || seq != _seq) return;
      setState(() {
        _recent = recent;
        _playlists = playlists;
        _liked = liked.length;
        _loaded = true;
      });
    } catch (_) {
      if (mounted && seq == _seq) setState(() => _loaded = true);
    }
  }

  Future<void> _newPlaylist() async {
    final name = await askMusicPlaylistName(context);
    if (name == null) return;
    final id = await _library.createPlaylist(name);
    if (mounted) await MusicRoutes.playlist(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    if (!_loaded) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_recent.isNotEmpty) ...[
          MusicSectionTitle(title: s.Mh_Recent, onMore: () => unawaited(MusicRoutes.history(context))),
          MusicCardRow(children: [
            for (final (i, t) in _recent.indexed)
              MusicCard(
                title: t.title,
                subtitle: t.subtitle,
                cover: t.cover,
                onTap: () => unawaited(MusicPlayback.instance.play(_recent, index: i)),
              ),
          ]),
        ],
        MusicSectionTitle(title: s.Mh_Your_Playlists, onMore: () => unawaited(MusicRoutes.playlists(context))),
        MusicCardRow(children: [
          MusicCard(
            key: const ValueKey('music-liked-card'),
            title: s.Mh_Liked,
            subtitle: s.Music_Track_Count(_liked),
            art: const MusicIconArt(icon: Icons.favorite_rounded, filled: true),
            onTap: () => unawaited(MusicRoutes.liked(context)),
          ),
          for (final p in _playlists)
            MusicCard(
              title: p.name,
              subtitle: s.Music_Track_Count(p.count),
              cover: p.covers.firstOrNull,
              icon: Icons.queue_music_rounded,
              onTap: () => unawaited(MusicRoutes.playlist(context, p.id)),
            ),
          MusicCard(
            key: const ValueKey('music-new-playlist-card'),
            title: s.Music_New_Playlist,
            art: const MusicIconArt(icon: Icons.add_rounded),
            onTap: () => unawaited(_newPlaylist()),
          ),
        ]),
      ],
    );
  }
}

/// The songs of the anime the user watches or finished on the active tracker.
class MusicFromYourList extends StatefulWidget {
  const MusicFromYourList({super.key});

  /// At most this many anime are asked.
  static const int maxAnime = 50;

  /// The AnimeThemes site of a tracker (null: Simkl or no account, no songs).
  static String? siteOf(AccountType? tracker) => switch (tracker) {
        AccountType.myanimelist => 'MAL',
        AccountType.anilist => 'ANILIST',
        AccountType.kitsu => 'KITSU',
        _ => null,
      };

  /// The watching anime, then the completed ones, at most [maxAnime].
  static List<int> idsOf(Map<int, String> statuses) => [
        for (final e in statuses.entries)
          if (e.value == 'watching') e.key,
        for (final e in statuses.entries)
          if (e.value == 'completed') e.key,
      ].take(maxAnime).toList();

  @override
  State<MusicFromYourList> createState() => _MusicFromYourListState();
}

class _MusicFromYourListState extends State<MusicFromYourList> {
  List<({MusicAnime anime, List<MusicTrack> tracks})> _entries = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  AccountType? _tracker() {
    try {
      final state = context.read<AccountBloc>().state;
      return state is AccountLoaded ? state.selectedAccountType : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    final tracker = _tracker();
    final site = MusicFromYourList.siteOf(tracker);
    if (tracker == null || site == null) return;
    try {
      final cache = ListStatusCache.instance;
      await cache.ensureLoaded();
      final ids = MusicFromYourList.idsOf(cache.statusesOf(tracker: tracker));
      if (ids.isEmpty) return;
      final entries = await MusicService.instance.animeByExternalIds(site, ids);
      if (!mounted) return;
      setState(() => _entries = [for (final e in entries) if (e.tracks.isNotEmpty) e]);
    } catch (_) {
      // Without an answer the section stays hidden: the rest of the home works.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_entries.isEmpty) return const SizedBox.shrink();
    final s = S.current;
    final all = [for (final e in _entries) ...e.tracks];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MusicSectionHeader(
          title: s.Mh_From_List,
          action: FilledButton.tonalIcon(
            onPressed: () => _shuffleAll(all),
            icon: const Icon(Icons.shuffle_rounded),
            label: Text(s.Mh_Play_All),
          ),
        ),
        MusicCardRow(children: [
          for (final e in _entries)
            MusicCard(
              title: e.anime.title,
              subtitle: s.Music_Track_Count(e.tracks.length),
              cover: e.anime.cover,
              icon: Icons.album_outlined,
              onTap: () => unawaited(MusicRoutes.anime(context, slug: e.anime.slug, title: e.anime.title)),
            ),
        ]),
      ],
    );
  }
}

/// AnimeThemes' most liked songs: ten, then all of them.
class MusicPopularSection extends StatefulWidget {
  const MusicPopularSection({super.key});

  /// Songs shown before "Show more".
  static const int collapsed = 10;

  @override
  State<MusicPopularSection> createState() => _MusicPopularSectionState();
}

class _MusicPopularSectionState extends State<MusicPopularSection> {
  List<MusicTrack>? _tracks;
  bool _failed = false;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final tracks = await MusicService.instance.popular();
      if (mounted) setState(() => _tracks = tracks);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final tracks = _tracks;
    final Widget body;
    if (_failed) {
      body = MusicLoadError(onRetry: () => unawaited(_load()));
    } else if (tracks == null) {
      body = const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
    } else if (tracks.isEmpty) {
      return const SizedBox.shrink();
    } else {
      final shown = _expanded ? tracks : tracks.take(MusicPopularSection.collapsed).toList();
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, t) in shown.indexed) MusicTrackTile(track: t, tracks: tracks, leadingNumber: i + 1),
          if (tracks.length > MusicPopularSection.collapsed)
            Align(
              child: TextButton.icon(
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(_expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded),
                label: Text(_expanded ? s.Mh_Show_Less : s.Mh_Show_More),
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MusicSectionHeader(
          title: s.Mh_Popular,
          action: tracks == null || tracks.isEmpty
              ? null
              : IconButton(
                  tooltip: s.Music_Shuffle,
                  onPressed: () => _shuffleAll(tracks),
                  icon: const Icon(Icons.shuffle_rounded),
                ),
        ),
        body,
      ],
    );
  }
}

/// The current season and the three before it, and a radio per decade.
class MusicSeasonsSection extends StatelessWidget {
  const MusicSeasonsSection({super.key});

  static const List<int> decades = [1990, 2000, 2010, 2020];

  static IconData iconOf(String season) => switch (season) {
        'WINTER' => Icons.ac_unit_rounded,
        'SPRING' => Icons.local_florist_outlined,
        'SUMMER' => Icons.wb_sunny_outlined,
        _ => Icons.eco_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final seasons = MusicSeasonId.of(DateTime.now()).lastSeasons(4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MusicSectionTitle(title: s.Mh_Seasons),
        SizedBox(
          height: 88,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: seasons.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final id = seasons[i];
              final current = i == 0;
              return Material(
                color: current ? scheme.secondaryContainer : scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => unawaited(MusicRoutes.season(context, year: id.year, season: id.season)),
                  child: SizedBox(
                    width: 156,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Icon(iconOf(id.season),
                              color: current ? scheme.onSecondaryContainer : scheme.primary),
                          Text(
                            id.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                                color: current ? scheme.onSecondaryContainer : scheme.onSurface),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 4),
          child: Text(s.Mh_By_Decade, style: theme.textTheme.titleSmall),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final d in decades)
                ActionChip(
                  avatar: const Icon(Icons.radio_rounded, size: 18),
                  label: Text(s.Mh_Decade(d)),
                  onPressed: () => unawaited(_radio(context, yearFrom: d, yearTo: d + 9)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
