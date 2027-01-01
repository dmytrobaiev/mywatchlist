import 'package:flutter/foundation.dart';

/// TMDB picture URLs (`https://image.tmdb.org/t/p/{size}{file_path}`); null for an empty path.
abstract final class SimklTmdbImages {
  static const String base = 'https://image.tmdb.org/t/p';

  static String? url(String? path, String size) {
    if (path == null || path.trim().isEmpty) return null;
    final p = path.trim();
    if (p.startsWith('http')) return p;
    return '$base/$size${p.startsWith('/') ? p : '/$p'}';
  }

  /// Card and list pictures.
  static String? small(String? path) => url(path, 'w185');

  /// The header carousel.
  static String? large(String? path) => url(path, 'w500');

  static String? original(String? path) => url(path, 'original');
}

String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));

double? _double(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

DateTime? _date(Object? v) {
  final t = _text(v);
  return t == null ? null : DateTime.tryParse(t);
}

List<Map<Object?, Object?>> _maps(Object? v) =>
    v is List ? [for (final e in v) if (e is Map) e] : const [];

/// One picture of a person (`images.profiles[]`).
@immutable
class SimklTmdbPhoto {
  final String filePath;
  final int? width;
  final int? height;
  final double? voteAverage;

  const SimklTmdbPhoto({required this.filePath, this.width, this.height, this.voteAverage});

  static SimklTmdbPhoto? fromJson(Map<Object?, Object?> m) {
    final path = _text(m['file_path']);
    if (path == null) return null;
    return SimklTmdbPhoto(
      filePath: path,
      width: _int(m['width']),
      height: _int(m['height']),
      voteAverage: _double(m['vote_average']),
    );
  }
}

/// Whether a credit is a movie or a TV show.
enum SimklTmdbMediaType {
  movie,
  tv;

  static SimklTmdbMediaType? of(Object? v) => switch (v) {
        'movie' => movie,
        'tv' => tv,
        _ => null,
      };
}

/// One title of a person's filmography: every credit of the person on that title in one
/// department, merged (several characters, several jobs, the episode count of the longest).
@immutable
class SimklTmdbCredit {
  final int id;
  final SimklTmdbMediaType mediaType;
  final String title;
  final String? posterPath;

  /// Release date of a movie, first air date of a show.
  final DateTime? date;

  /// `Acting` for a cast credit, else the crew department (`Directing`, `Writing`...).
  final String department;

  /// Characters played (cast) or jobs held (crew), in TMDB's order, without duplicates.
  final List<String> roles;
  final int? episodeCount;
  final double? voteAverage;
  final int voteCount;
  final double popularity;
  final List<int> genreIds;

  /// TMDB's billing position on the title (cast), null for crew.
  final int? order;

  const SimklTmdbCredit({
    required this.id,
    required this.mediaType,
    required this.title,
    required this.department,
    this.posterPath,
    this.date,
    this.roles = const [],
    this.episodeCount,
    this.voteAverage,
    this.voteCount = 0,
    this.popularity = 0,
    this.genreIds = const [],
    this.order,
  });

  bool get isTv => mediaType == SimklTmdbMediaType.tv;
  int? get year => date?.year;
  String? get posterUrl => SimklTmdbImages.small(posterPath);

  /// The roles as one line ("Tony Stark / Iron Man", "Director, Writer").
  String get roleLine => roles.join(department == SimklTmdbPerson.acting ? ' / ' : ', ');

  /// Talk shows (10767) and news (10763) are not what a person is known for.
  bool get isTalkOrNews => isTv && (genreIds.contains(10767) || genreIds.contains(10763));

  static SimklTmdbCredit? fromJson(Map<Object?, Object?> m, {required bool cast}) {
    final id = _int(m['id']);
    final type = SimklTmdbMediaType.of(m['media_type']);
    final title = _text(m['title']) ?? _text(m['name']) ?? _text(m['original_title']) ?? _text(m['original_name']);
    if (id == null || type == null || title == null) return null;
    final role = cast ? _text(m['character']) : _text(m['job']);
    final genres = m['genre_ids'];
    return SimklTmdbCredit(
      id: id,
      mediaType: type,
      title: title,
      posterPath: _text(m['poster_path']),
      date: _date(m['release_date']) ?? _date(m['first_air_date']),
      department: cast ? SimklTmdbPerson.acting : (_text(m['department']) ?? 'Crew'),
      roles: [if (role != null) role],
      episodeCount: _int(m['episode_count']),
      voteAverage: _double(m['vote_average']),
      voteCount: _int(m['vote_count']) ?? 0,
      popularity: _double(m['popularity']) ?? 0,
      genreIds: genres is List ? [for (final g in genres) if (_int(g) case final i?) i] : const [],
      order: cast ? _int(m['order']) : null,
    );
  }

  SimklTmdbCredit _merge(SimklTmdbCredit other) => SimklTmdbCredit(
        id: id,
        mediaType: mediaType,
        title: title,
        department: department,
        posterPath: posterPath ?? other.posterPath,
        date: date ?? other.date,
        roles: [...roles, for (final r in other.roles) if (!roles.contains(r)) r],
        episodeCount: switch ((episodeCount, other.episodeCount)) {
          (final a?, final b?) => a > b ? a : b,
          (final a, final b) => a ?? b,
        },
        voteAverage: voteAverage ?? other.voteAverage,
        voteCount: voteCount > other.voteCount ? voteCount : other.voteCount,
        popularity: popularity > other.popularity ? popularity : other.popularity,
        genreIds: genreIds.isNotEmpty ? genreIds : other.genreIds,
        order: switch ((order, other.order)) {
          (final a?, final b?) => a < b ? a : b,
          (final a, final b) => a ?? b,
        },
      );

  /// Merges the credits of the same title in the same department (TMDB lists one credit per
  /// character or per job), keeping the first one's position.
  static List<SimklTmdbCredit> merged(Iterable<SimklTmdbCredit> credits) {
    final byKey = <String, SimklTmdbCredit>{};
    for (final c in credits) {
      final key = '${c.mediaType.name}:${c.id}:${c.department}';
      final prev = byKey[key];
      byKey[key] = prev == null ? c : prev._merge(c);
    }
    return byKey.values.toList();
  }
}

/// A person from `GET /tmdb/person/{id}` (TMDB's `/person` with `images`, `combined_credits`,
/// `external_ids` and `translations` appended).
@immutable
class SimklTmdbPerson {
  static const String acting = 'Acting';

  final int id;
  final String name;
  final List<String> alsoKnownAs;
  final String? knownForDepartment;
  final DateTime? birthday;
  final DateTime? deathday;
  final String? placeOfBirth;
  final String? profilePath;
  final String? homepage;

  /// The biography to show: in the app's language when TMDB has it, else in English.
  final String biography;

  /// ISO 639-1 code of [biography] ("en" when the English text stands in).
  final String biographyLanguage;
  final List<SimklTmdbPhoto> photos;

  /// Every credit, merged per title and department (see [SimklTmdbCredit.merged]).
  final List<SimklTmdbCredit> credits;

  /// `external_ids` (imdb_id, instagram_id, twitter_id, facebook_id, tiktok_id, youtube_id,
  /// wikidata_id), only the non-empty ones.
  final Map<String, String> externalIds;

  const SimklTmdbPerson({
    required this.id,
    required this.name,
    this.alsoKnownAs = const [],
    this.knownForDepartment,
    this.birthday,
    this.deathday,
    this.placeOfBirth,
    this.profilePath,
    this.homepage,
    this.biography = '',
    this.biographyLanguage = 'en',
    this.photos = const [],
    this.credits = const [],
    this.externalIds = const {},
  });

  String get pageUrl => 'https://www.themoviedb.org/person/$id';

  /// The header pictures: the main profile first, then the other photos, each once.
  List<String> get pictureUrls {
    final paths = <String>[
      if (profilePath != null) profilePath!,
      for (final p in photos) if (p.filePath != profilePath) p.filePath,
    ];
    return [for (final p in paths.toSet()) if (SimklTmdbImages.large(p) case final u?) u];
  }

  /// Age in whole years at [now], or at the death day.
  int? ageAt(DateTime now) {
    final born = birthday;
    if (born == null) return null;
    final end = deathday ?? now;
    var age = end.year - born.year;
    if (end.month < born.month || (end.month == born.month && end.day < born.day)) age--;
    return age < 0 ? null : age;
  }

  /// The departments of [credits], [knownForDepartment] first, then by number of titles.
  List<String> get departments {
    final count = <String, int>{};
    for (final c in credits) {
      count[c.department] = (count[c.department] ?? 0) + 1;
    }
    final list = count.keys.toList()
      ..sort((a, b) {
        if (a == knownForDepartment) return -1;
        if (b == knownForDepartment) return 1;
        final byCount = count[b]!.compareTo(count[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return list;
  }

  /// TMDB's "Known for": the titles of the main department with the most votes (talk shows and
  /// news left out), one per title, [limit] at most.
  List<SimklTmdbCredit> knownFor({int limit = 8}) {
    final dept = departments.isEmpty ? null : departments.first;
    final pool = [for (final c in credits) if (c.department == dept && !c.isTalkOrNews) c]
      ..sort((a, b) {
        final byVotes = b.voteCount.compareTo(a.voteCount);
        return byVotes != 0 ? byVotes : b.popularity.compareTo(a.popularity);
      });
    final seen = <String>{};
    return [
      for (final c in pool)
        if (seen.add('${c.mediaType.name}:${c.id}')) c,
    ].take(limit).toList();
  }

  /// Links of [externalIds] and [homepage], as URLs.
  List<String> get linkUrls {
    final ids = externalIds;
    return [
      if (ids['imdb_id'] case final v?) 'https://www.imdb.com/name/$v',
      if (ids['instagram_id'] case final v?) 'https://www.instagram.com/$v',
      if (ids['twitter_id'] case final v?) 'https://x.com/$v',
      if (ids['tiktok_id'] case final v?) 'https://www.tiktok.com/@$v',
      if (ids['youtube_id'] case final v?) 'https://www.youtube.com/${v.startsWith('UC') ? 'channel/$v' : '@$v'}',
      if (ids['facebook_id'] case final v?) 'https://www.facebook.com/$v',
      if (homepage != null) homepage!,
    ];
  }

  /// Null when the answer has no id or name. [language] is the requested language
  /// ("fr-FR", "pt-BR", "ja"): its biography is picked from `translations`.
  static SimklTmdbPerson? fromJson(Object? json, {String language = 'en'}) {
    if (json is! Map) return null;
    final id = _int(json['id']);
    final name = _text(json['name']);
    if (id == null || name == null) return null;

    final images = json['images'];
    final photos = [
      for (final m in _maps(images is Map ? images['profiles'] : null))
        if (SimklTmdbPhoto.fromJson(m) case final p?) p,
    ];

    final combined = json['combined_credits'];
    final raw = <SimklTmdbCredit>[
      if (combined is Map) ...[
        for (final m in _maps(combined['cast']))
          if (SimklTmdbCredit.fromJson(m, cast: true) case final c?) c,
        for (final m in _maps(combined['crew']))
          if (SimklTmdbCredit.fromJson(m, cast: false) case final c?) c,
      ],
    ];

    final ext = json['external_ids'];
    final externalIds = <String, String>{
      if (ext is Map)
        for (final e in ext.entries)
          if (e.key case final String k)
            if (_text(e.value) case final v?) k: v,
    };
    if (_text(json['imdb_id']) case final imdb? when !externalIds.containsKey('imdb_id')) {
      externalIds['imdb_id'] = imdb;
    }

    final (bio, bioLang) = _pickBiography(json, language);
    final aka = json['also_known_as'];
    return SimklTmdbPerson(
      id: id,
      name: name,
      alsoKnownAs: aka is List ? [for (final a in aka) if (_text(a) case final t? when t != name) t] : const [],
      knownForDepartment: _text(json['known_for_department']),
      birthday: _date(json['birthday']),
      deathday: _date(json['deathday']),
      placeOfBirth: _text(json['place_of_birth']),
      profilePath: _text(json['profile_path']),
      homepage: _text(json['homepage']),
      biography: bio,
      biographyLanguage: bioLang,
      photos: photos,
      credits: SimklTmdbCredit.merged(raw),
      externalIds: externalIds,
    );
  }

  /// The requested language's biography (same region first), else the top-level one, else
  /// English.
  static (String, String) _pickBiography(Map<Object?, Object?> json, String language) {
    final parts = language.split(RegExp('[_-]'));
    final lang = parts.first.toLowerCase();
    final region = parts.length > 1 ? parts[1].toUpperCase() : null;
    final tr = json['translations'];
    final list = _maps(tr is Map ? tr['translations'] : tr);
    String? bioOf(Map<Object?, Object?> t) {
      final data = t['data'];
      return data is Map ? _text(data['biography']) : null;
    }

    String? find(String l, {String? r}) {
      for (final t in list) {
        if (t['iso_639_1'] != l) continue;
        if (r != null && t['iso_3166_1'] != r) continue;
        if (bioOf(t) case final b?) return b;
      }
      return null;
    }

    final own = (region == null ? null : find(lang, r: region)) ?? find(lang);
    if (own != null) return (own, lang);
    final en = find('en', r: 'US') ?? find('en');
    final top = _text(json['biography']);
    // TMDB may answer the English text for a language it has no biography in.
    if (top != null) return (top, top == en ? 'en' : lang);
    if (en != null) return (en, 'en');
    return ('', lang);
  }
}

/// One actor of a title: `credits.cast[]` of a movie or `aggregate_credits.cast[]` of a show
/// (whose `roles[]` carry the characters and their episode counts).
@immutable
class SimklTmdbCastMember {
  final int id;
  final String name;
  final List<String> roles;
  final String? profilePath;
  final int? episodeCount;
  final int order;

  const SimklTmdbCastMember({
    required this.id,
    required this.name,
    this.roles = const [],
    this.profilePath,
    this.episodeCount,
    this.order = 9999,
  });

  String get character => roles.join(' / ');
  String? get profileUrl => SimklTmdbImages.small(profilePath);

  static SimklTmdbCastMember? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = _int(json['id']);
    final name = _text(json['name']) ?? _text(json['original_name']);
    if (id == null || name == null) return null;
    final roles = <String>[];
    int? episodes = _int(json['total_episode_count']);
    final list = _maps(json['roles']);
    if (list.isNotEmpty) {
      var sum = 0;
      for (final r in list) {
        if (_text(r['character']) case final c? when !roles.contains(c)) roles.add(c);
        sum += _int(r['episode_count']) ?? 0;
      }
      episodes ??= sum > 0 ? sum : null;
    } else if (_text(json['character']) case final c?) {
      roles.addAll(c.split(RegExp(r'\s+/\s+')).where((s) => s.isNotEmpty));
    }
    return SimklTmdbCastMember(
      id: id,
      name: name,
      roles: roles,
      profilePath: _text(json['profile_path']),
      episodeCount: episodes ?? _int(json['episode_count']),
      order: _int(json['order']) ?? 9999,
    );
  }
}

/// One person of a title's crew in one department, every job merged.
@immutable
class SimklTmdbCrewMember {
  final int id;
  final String name;
  final String department;
  final List<String> jobs;
  final String? profilePath;
  final int? episodeCount;

  const SimklTmdbCrewMember({
    required this.id,
    required this.name,
    required this.department,
    this.jobs = const [],
    this.profilePath,
    this.episodeCount,
  });

  String get jobLine => jobs.join(', ');
  String? get profileUrl => SimklTmdbImages.small(profilePath);

  static SimklTmdbCrewMember? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = _int(json['id']);
    final name = _text(json['name']) ?? _text(json['original_name']);
    if (id == null || name == null) return null;
    final jobs = <String>[];
    final list = _maps(json['jobs']);
    if (list.isNotEmpty) {
      for (final j in list) {
        if (_text(j['job']) case final t? when !jobs.contains(t)) jobs.add(t);
      }
    } else if (_text(json['job']) case final t?) {
      jobs.add(t);
    }
    return SimklTmdbCrewMember(
      id: id,
      name: name,
      department: _text(json['department']) ?? _text(json['known_for_department']) ?? 'Crew',
      jobs: jobs,
      profilePath: _text(json['profile_path']),
      episodeCount: _int(json['total_episode_count']) ?? _int(json['episode_count']),
    );
  }
}

/// Cast and crew of a movie (`credits`) or a show (`aggregate_credits`).
@immutable
class SimklTmdbCredits {
  final List<SimklTmdbCastMember> cast;
  final List<SimklTmdbCrewMember> crew;

  const SimklTmdbCredits({this.cast = const [], this.crew = const []});

  bool get isEmpty => cast.isEmpty && crew.isEmpty;

  /// Reads `aggregate_credits` (a show), else `credits` (a movie), else the object itself.
  static SimklTmdbCredits fromJson(Object? json) {
    if (json is! Map) return const SimklTmdbCredits();
    final Object? block = json['aggregate_credits'] is Map
        ? json['aggregate_credits']
        : (json['credits'] is Map ? json['credits'] : json);
    if (block is! Map) return const SimklTmdbCredits();
    final cast = <SimklTmdbCastMember>[];
    final seenCast = <int, int>{};
    for (final m in _maps(block['cast'])) {
      final c = SimklTmdbCastMember.fromJson(m);
      if (c == null) continue;
      final at = seenCast[c.id];
      if (at == null) {
        seenCast[c.id] = cast.length;
        cast.add(c);
      } else {
        final prev = cast[at];
        cast[at] = SimklTmdbCastMember(
          id: prev.id,
          name: prev.name,
          roles: [...prev.roles, for (final r in c.roles) if (!prev.roles.contains(r)) r],
          profilePath: prev.profilePath ?? c.profilePath,
          episodeCount: prev.episodeCount ?? c.episodeCount,
          order: prev.order < c.order ? prev.order : c.order,
        );
      }
    }
    cast.sort((a, b) => a.order.compareTo(b.order));

    final crew = <SimklTmdbCrewMember>[];
    final seenCrew = <String, int>{};
    for (final m in _maps(block['crew'])) {
      final c = SimklTmdbCrewMember.fromJson(m);
      if (c == null) continue;
      final key = '${c.id}:${c.department}';
      final at = seenCrew[key];
      if (at == null) {
        seenCrew[key] = crew.length;
        crew.add(c);
      } else {
        final prev = crew[at];
        crew[at] = SimklTmdbCrewMember(
          id: prev.id,
          name: prev.name,
          department: prev.department,
          jobs: [...prev.jobs, for (final j in c.jobs) if (!prev.jobs.contains(j)) j],
          profilePath: prev.profilePath ?? c.profilePath,
          episodeCount: switch ((prev.episodeCount, c.episodeCount)) {
            (final a?, final b?) => a > b ? a : b,
            (final a, final b) => a ?? b,
          },
        );
      }
    }
    return SimklTmdbCredits(cast: cast, crew: crew);
  }

  /// The crew by department, in TMDB's usual order (Directing, Writing, Production...), then
  /// the others alphabetically (computed once).
  Map<String, List<SimklTmdbCrewMember>> get crewByDepartment => _crewByDepartment[this] ??= _groupCrew();

  static final _crewByDepartment = Expando<Map<String, List<SimklTmdbCrewMember>>>();

  Map<String, List<SimklTmdbCrewMember>> _groupCrew() {
    const order = [
      'Directing', 'Writing', 'Production', 'Creator', 'Sound', 'Camera', 'Editing', 'Art',
      'Visual Effects', 'Costume & Make-Up', 'Lighting', 'Crew',
    ];
    final groups = <String, List<SimklTmdbCrewMember>>{};
    for (final c in crew) {
      (groups[c.department] ??= []).add(c);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) {
        final ia = order.indexOf(a), ib = order.indexOf(b);
        if (ia != -1 && ib != -1) return ia.compareTo(ib);
        if (ia != -1) return -1;
        if (ib != -1) return 1;
        return a.compareTo(b);
      });
    return {for (final k in keys) k: groups[k]!};
  }
}
