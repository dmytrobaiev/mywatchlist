import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/meta/meta_api.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';

// The music pages' data, read from AnimeThemes' GraphQL answers (the shape of
// `MusicQueryPack.schema` 1). Every model has `toJson` / `fromJson` in that same shape, so
// the disk cache, the playlists and the history store them as AnimeThemes gave them.

Map<String, dynamic>? _map(Object? v) => v is Map<String, dynamic>
    ? v
    : v is Map
        ? v.cast<String, dynamic>()
        : null;

List<Map<String, dynamic>> _list(Object? v) {
  // A connection (`{nodes: [...]}`) or a pagination (`{data: [...]}`) or a plain list.
  final m = _map(v);
  final raw = m == null ? v : (m['nodes'] ?? m['data']);
  if (raw is! List) return const [];
  return [for (final e in raw) if (_map(e) case final x?) x];
}

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));

/// The JPG / PNG picture of [facet] (AnimeThemes' small covers are AVIF, which Flutter does not
/// decode): `LARGE_COVER` first.
String? _image(Object? images, {String facet = 'LARGE_COVER'}) {
  final all = _list(images);
  String? ok(Map<String, dynamic> i) {
    final link = _str(i['link']);
    if (link == null || link.toLowerCase().endsWith('.avif')) return null;
    return link;
  }

  for (final i in all) {
    if (i['facet'] == facet) {
      if (ok(i) case final l?) return l;
    }
  }
  for (final i in all) {
    if (ok(i) case final l?) return l;
  }
  return null;
}

/// An anime of AnimeThemes, with its ids on the trackers.
@immutable
class MusicAnime {
  final String slug;
  final String title;
  final String? titleEnglish;
  final String? titleNative;
  final int? year;

  /// `WINTER`, `SPRING`, `SUMMER`, `FALL`.
  final String? season;

  /// `TV`, `MOVIE`, `OVA`…
  final String? format;
  final String? cover;
  final int? malId;
  final int? anilistId;
  final int? kitsuId;

  /// The franchises it belongs to (`slug`, title).
  final List<({String slug, String title})> series;

  /// The raw AnimeThemes object (kept for [toJson]).
  final Map<String, dynamic> raw;

  const MusicAnime({
    required this.slug,
    required this.title,
    this.titleEnglish,
    this.titleNative,
    this.year,
    this.season,
    this.format,
    this.cover,
    this.malId,
    this.anilistId,
    this.kitsuId,
    this.series = const [],
    this.raw = const {},
  });

  /// The id of the anime on [tracker] (`MAL`, `ANILIST`, `KITSU`).
  int? idOn(String tracker) => switch (tracker) {
        'MAL' => malId,
        'ANILIST' => anilistId,
        'KITSU' => kitsuId,
        _ => null,
      };

  static MusicAnime? fromJson(Object? json) {
    final m = _map(json);
    if (m == null) return null;
    final slug = _str(m['slug']);
    final t = _map(m['title']);
    final title = _str(t?['romaji']) ?? _str(t?['english']) ?? _str(t?['native']) ?? _str(m['name']);
    if (slug == null || title == null) return null;
    int? id(String site) {
      for (final r in _list(m['resourcesV2'])) {
        if (r['site'] == site) return _int(r['externalId']);
      }
      return null;
    }

    final raw = Map<String, dynamic>.of(m)..remove('themes');
    return MusicAnime(
      slug: slug,
      title: title,
      titleEnglish: _str(t?['english']),
      titleNative: _str(t?['native']),
      year: _int(m['year']),
      season: _str(m['season']),
      format: _str(m['format']),
      cover: _image(m['imagesV2']),
      malId: id('MAL'),
      anilistId: id('ANILIST'),
      kitsuId: id('KITSU'),
      series: [
        for (final s in _list(m['series']))
          if (_str(s['slug']) case final slug?)
            (slug: slug, title: _str(_map(s['title'])?['romaji']) ?? slug),
      ],
      raw: raw,
    );
  }

  Map<String, dynamic> toJson() => raw;

  @override
  bool operator ==(Object other) => other is MusicAnime && other.slug == slug;

  @override
  int get hashCode => slug.hashCode;
}

/// A performer of a song, as a link to their page.
@immutable
class MusicArtistRef {
  final String slug;
  final String name;

  /// "Mikasa" for a character song.
  final String? as;
  final String? image;

  const MusicArtistRef({required this.slug, required this.name, this.as, this.image});
}

/// One opening, ending or insert song of an anime: what the music pages list, queue, like and
/// save in playlists.
@immutable
class MusicTrack {
  final MusicAnime anime;

  /// The song as the anime pages show it (title, artists, versions, video and sound links).
  final MetaTheme theme;
  final List<MusicArtistRef> performers;

  /// The raw AnimeThemes theme (kept for [toJson]).
  final Map<String, dynamic> raw;

  const MusicTrack({
    required this.anime,
    required this.theme,
    this.performers = const [],
    this.raw = const {},
  });

  /// Stable id of the song across sessions: `kimetsu_no_yaiba/OP1`.
  String get key => '${anime.slug}/${theme.slug}';

  String get title => theme.title ?? theme.slug;

  /// "LiSA", else the anime's title.
  String get subtitle => theme.artists.isNotEmpty ? theme.artistLine : anime.title;

  /// The song's picture: the anime's cover, else the first performer's picture.
  String? get cover => anime.cover ?? performers.map((p) => p.image).whereType<String>().firstOrNull;

  /// What [ThemePlayer] plays. Its id is the anime's MAL id when known (the anime pages'
  /// players then show the same song as playing), else a negative id from AnimeThemes.
  ThemeTrack toThemeTrack() => ThemeTrack(
        theme: theme,
        animeId: anime.malId ?? -(_int(anime.raw['id']) ?? anime.slug.hashCode.abs()),
        animeTitle: anime.title,
        animeCover: cover,
      );

  /// A track of [anime] from an AnimeThemes theme; null when it has no playable video.
  static MusicTrack? fromTheme(Object? json, {MusicAnime? anime}) {
    final m = _map(json);
    if (m == null) return null;
    final owner = anime ?? MusicAnime.fromJson(m['anime']);
    if (owner == null) return null;
    final meta = MetaTheme.fromJson(themeToMetaJson(m));
    if (meta == null) return null;
    return MusicTrack(
      anime: owner,
      theme: meta,
      performers: [
        for (final p in _performers(m))
          if (_map(p['artist']) case final a?)
            if (_str(a['slug']) case final slug?)
              MusicArtistRef(
                slug: slug,
                name: _str(_map(a['name'])?['main']) ?? slug,
                as: _str(p['as']),
                image: _image(a['imagesV2']),
              ),
      ],
      raw: Map<String, dynamic>.of(m)..remove('anime'),
    );
  }

  /// Every playable track of an anime object that has its `themes`, openings first.
  static List<MusicTrack> ofAnime(Object? json) {
    final m = _map(json);
    final anime = MusicAnime.fromJson(m);
    if (m == null || anime == null) return const [];
    final tracks = [
      for (final t in _list(m['themes']))
        if (fromTheme(t, anime: anime) case final track?) track,
    ];
    tracks.sort(compareTracks);
    return tracks;
  }

  /// OP, then ED, then IN; by number inside a type.
  static int compareTracks(MusicTrack a, MusicTrack b) {
    int order(String type) => switch (type) { 'OP' => 0, 'ED' => 1, 'IN' => 2, _ => 3 };
    return order(a.theme.type).compareTo(order(b.theme.type)) != 0
        ? order(a.theme.type).compareTo(order(b.theme.type))
        : a.theme.sequence.compareTo(b.theme.sequence);
  }

  Map<String, dynamic> toJson() => {...raw, 'anime': anime.toJson()};

  static MusicTrack? fromJson(Object? json) => fromTheme(json);

  @override
  bool operator ==(Object other) => other is MusicTrack && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// The song's performers, most relevant first (every credited artist when none performs).
List<Map<String, dynamic>> _performers(Map<String, dynamic> theme) {
  final staff = [..._list(_map(theme['song'])?['staff'])]
    ..sort((a, b) => (_int(a['relevance']) ?? 99).compareTo(_int(b['relevance']) ?? 99));
  final singing = staff.where((s) => s['role'] == 'Performance').toList();
  return singing.isNotEmpty ? singing : staff;
}

/// Whether adult versions play (Settings > Adult content). AnimeThemes marks some videos
/// `nsfw`; while this says no, those versions are left out, and a song with no other version is
/// not listed. Set once at startup (`main.dart`); tests keep the default.
bool Function() musicAdultAllowed = () => true;

/// An AnimeThemes theme in the metadata server's `/themes` shape, read by [MetaTheme.fromJson]
/// (the same rules as the server: the creditless, no-overlap, sharpest video of each version).
@visibleForTesting
Map<String, dynamic> themeToMetaJson(Map<String, dynamic> t) {
  final versions = <Map<String, dynamic>>[];
  final adult = musicAdultAllowed();
  for (final e in _list(t['entries'])) {
    if (!adult && e['nsfw'] == true) continue;
    final videos = _list(e['videos']).where((v) => _str(v['link']) != null).toList();
    if (videos.isEmpty) continue;
    int score(Map<String, dynamic> v) =>
        (v['nc'] == true ? 4000 : 0) +
        (v['overlap'] == 'NONE' ? 2000 : 0) +
        (v['lyrics'] == true ? 0 : 1000) +
        (_int(v['resolution']) ?? 0);
    videos.sort((a, b) => score(b).compareTo(score(a)));
    final best = videos.first;
    versions.add({
      'version': _int(e['version']) ?? 1,
      'episodes': _str(e['episodes']),
      'spoiler': e['spoiler'] == true,
      'nsfw': e['nsfw'] == true,
      'video': _str(best['link']),
      'creditless': best['nc'] == true,
      'audio': _str(_map(best['audio'])?['link']),
    });
  }
  final song = _map(t['song']);
  final title = _map(song?['title']);
  final type = _str(t['type']) ?? 'OP';
  final sequence = _int(t['sequence']) ?? 1;
  String? picture;
  for (final p in _performers(t)) {
    picture = _image(_map(p['artist'])?['imagesV2']);
    if (picture != null) break;
  }
  return {
    'slug': _str(t['slug']) ?? '$type$sequence',
    'type': type,
    'sequence': sequence,
    'title': _str(title?['romaji']) ?? _str(title?['native']),
    'artists': [
      for (final p in _performers(t))
        if (_str(_map(_map(p['artist'])?['name'])?['main']) case final name?)
          _str(p['as']) == null ? name : '$name (as ${_str(p['as'])})',
    ],
    'cover': picture,
    'versions': versions,
  };
}

/// An artist's page: their picture and every song they perform or are credited on.
@immutable
class MusicArtist {
  final String slug;
  final String name;
  final String? nameNative;
  final String? image;
  final String? information;
  final List<MusicTrack> tracks;

  const MusicArtist({
    required this.slug,
    required this.name,
    this.nameNative,
    this.image,
    this.information,
    this.tracks = const [],
  });

  static MusicArtist? fromJson(Object? json) {
    final m = _map(json);
    if (m == null) return null;
    final slug = _str(m['slug']);
    if (slug == null) return null;
    final name = _map(m['name']);
    final seen = <String>{};
    final tracks = <MusicTrack>[];
    for (final staff in _list(m['songStaff'])) {
      for (final t in _list(_map(staff['song'])?['themes'])) {
        final track = MusicTrack.fromTheme(t);
        if (track != null && seen.add(track.key)) tracks.add(track);
      }
    }
    // Newest first.
    tracks.sort((a, b) => (b.anime.year ?? 0).compareTo(a.anime.year ?? 0));
    return MusicArtist(
      slug: slug,
      name: _str(name?['main']) ?? slug,
      nameNative: _str(name?['native']),
      image: _image(m['imagesV2']),
      information: _str(m['information']),
      tracks: tracks,
    );
  }
}

/// A franchise ("saga") and its anime, oldest first, each with its songs.
@immutable
class MusicSeries {
  final String slug;
  final String title;
  final List<({MusicAnime anime, List<MusicTrack> tracks})> entries;

  const MusicSeries({required this.slug, required this.title, this.entries = const []});

  List<MusicTrack> get tracks => [for (final e in entries) ...e.tracks];

  static MusicSeries? fromJson(Object? json) {
    final m = _map(json);
    if (m == null) return null;
    final slug = _str(m['slug']);
    if (slug == null) return null;
    final entries = <({MusicAnime anime, List<MusicTrack> tracks})>[
      for (final a in _list(m['anime']))
        if (MusicAnime.fromJson(a) case final anime?) (anime: anime, tracks: MusicTrack.ofAnime(a)),
    ]..sort((a, b) => (a.anime.year ?? 9999).compareTo(b.anime.year ?? 9999));
    return MusicSeries(slug: slug, title: _str(_map(m['title'])?['romaji']) ?? slug, entries: entries);
  }
}

/// What a search found.
@immutable
class MusicSearchResult {
  final List<MusicTrack> tracks;
  final List<MusicAnime> anime;

  /// Tracks of each anime found, by slug.
  final Map<String, List<MusicTrack>> animeTracks;
  final List<MusicArtistRef> artists;
  final List<({String slug, String title})> series;

  const MusicSearchResult({
    this.tracks = const [],
    this.anime = const [],
    this.animeTracks = const {},
    this.artists = const [],
    this.series = const [],
  });

  bool get isEmpty => tracks.isEmpty && anime.isEmpty && artists.isEmpty && series.isEmpty;

  static MusicSearchResult fromJson(Object? json) {
    final m = _map(json) ?? const {};
    final anime = <MusicAnime>[];
    final animeTracks = <String, List<MusicTrack>>{};
    for (final a in _list(m['anime'])) {
      final parsed = MusicAnime.fromJson(a);
      if (parsed == null) continue;
      anime.add(parsed);
      animeTracks[parsed.slug] = MusicTrack.ofAnime(a);
    }
    return MusicSearchResult(
      tracks: [
        for (final t in _list(m['themes']))
          if (MusicTrack.fromTheme(t) case final track?) track,
      ],
      anime: anime,
      animeTracks: animeTracks,
      artists: [
        for (final a in _list(m['artists']))
          if (_str(a['slug']) case final slug?)
            MusicArtistRef(
              slug: slug,
              name: _str(_map(a['name'])?['main']) ?? slug,
              image: _image(a['imagesV2']),
            ),
      ],
      series: [
        for (final s in _list(m['series']))
          if (_str(s['slug']) case final slug?)
            (slug: slug, title: _str(_map(s['title'])?['romaji']) ?? slug),
      ],
    );
  }
}

/// A season of anime (`FALL` 2022) and every song of it.
@immutable
class MusicSeason {
  final int year;
  final String season;
  final List<({MusicAnime anime, List<MusicTrack> tracks})> entries;

  const MusicSeason({required this.year, required this.season, this.entries = const []});

  List<MusicTrack> get tracks => [for (final e in entries) ...e.tracks];
}
