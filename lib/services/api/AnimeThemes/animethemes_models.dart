import 'package:flutter/foundation.dart';

/// External link associated with an AnimeThemes artist.
@immutable
class AnimeThemeLink {
  final String site;
  final String url;

  const AnimeThemeLink({required this.site, required this.url});

  factory AnimeThemeLink.fromJson(Map<String, dynamic> json) => AnimeThemeLink(
        site: (json['site'] as String?)?.trim() ?? 'Link',
        url: (json['link'] as String?)?.trim() ?? '',
      );
}

/// Artist / performer from AnimeThemes API.
@immutable
class AnimeThemeArtist {
  final int id;
  final String name;
  final String slug;
  final String? imageUrl;
  final List<AnimeThemeLink> resources;
  final List<AnimeThemeTrack> themes;

  const AnimeThemeArtist({
    required this.id,
    required this.name,
    required this.slug,
    this.imageUrl,
    this.resources = const [],
    this.themes = const [],
  });
}

/// One version/entry of an anime theme with direct WebM video & Ogg audio streams.
@immutable
class AnimeThemeEntry {
  final int version;
  final String? episodes;
  final bool nsfw;
  final bool spoiler;
  final String? notes;
  final String? videoUrl;
  final String? audioUrl;

  const AnimeThemeEntry({
    this.version = 1,
    this.episodes,
    this.nsfw = false,
    this.spoiler = false,
    this.notes,
    this.videoUrl,
    this.audioUrl,
  });

  bool get hasMedia =>
      (videoUrl != null && videoUrl!.isNotEmpty) ||
      (audioUrl != null && audioUrl!.isNotEmpty);
}

/// A single Opening (`OP`) or Ending (`ED`) theme track from AnimeThemes.
@immutable
class AnimeThemeTrack {
  final int id;
  final String animeTitle;
  final String? animeCoverUrl;
  final int? malId;
  final String type; // 'OP' or 'ED'
  final int sequence;
  final String slug; // e.g. 'OP1', 'ED2'
  final String songTitle;
  final List<AnimeThemeArtist> artists;
  final List<AnimeThemeEntry> entries;

  const AnimeThemeTrack({
    required this.id,
    required this.animeTitle,
    this.animeCoverUrl,
    this.malId,
    required this.type,
    this.sequence = 1,
    required this.slug,
    required this.songTitle,
    this.artists = const [],
    this.entries = const [],
  });

  bool get isOpening => type.toUpperCase() == 'OP';

  AnimeThemeEntry? get primaryEntry {
    for (final e in entries) {
      if (e.hasMedia) return e;
    }
    return entries.isNotEmpty ? entries.first : null;
  }

  String? get videoUrl => primaryEntry?.videoUrl;
  String? get audioUrl => primaryEntry?.audioUrl;
  bool get hasPlayableMedia => primaryEntry?.hasMedia ?? false;

  String get artistsText => artists.map((a) => a.name).join(', ');

  String get typeSequenceLabel {
    final prefix = isOpening ? 'Opening' : 'Ending';
    return sequence > 0 ? '$prefix $sequence' : prefix;
  }

  String get shortSlug => slug.isNotEmpty ? slug : '${type.toUpperCase()}$sequence';

  String? get episodesLabel {
    final raw = primaryEntry?.episodes?.trim();
    if (raw == null || raw.isEmpty) return null;
    if (raw.contains('-')) {
      return 'Eps ${raw.replaceAll('-', ' to ')}';
    }
    return 'Ep $raw';
  }

  String get listSubtitle {
    final parts = <String>[
      if (artistsText.isNotEmpty) artistsText,
      shortSlug,
      if (episodesLabel != null) episodesLabel!,
    ];
    return parts.join(' · ');
  }

  String get playerMetaLine {
    final parts = <String>[
      if (animeTitle.isNotEmpty) animeTitle,
      typeSequenceLabel,
      if (episodesLabel != null) episodesLabel!,
    ];
    return parts.join(' · ');
  }

  String _musicQuery() => Uri.encodeQueryComponent(
        [songTitle, if (artistsText.isNotEmpty) artistsText].join(' '),
      );

  String get spotifySearchUrl => 'https://open.spotify.com/search/${_musicQuery()}';
  String get youtubeMusicSearchUrl =>
      'https://music.youtube.com/search?q=${_musicQuery()}';
  String get appleMusicSearchUrl =>
      'https://music.apple.com/search?term=${_musicQuery()}';
}

/// All openings and endings for one anime fetched from AnimeThemes.
@immutable
class AnimeThemesBundle {
  final String animeTitle;
  final String? coverUrl;
  final List<AnimeThemeTrack> openings;
  final List<AnimeThemeTrack> endings;

  const AnimeThemesBundle({
    required this.animeTitle,
    this.coverUrl,
    required this.openings,
    required this.endings,
  });

  List<AnimeThemeTrack> get all => [...openings, ...endings];
  bool get isEmpty => openings.isEmpty && endings.isEmpty;
}
