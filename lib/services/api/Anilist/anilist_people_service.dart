import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_actions.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_disk_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/cache/session_memo.dart';
import 'package:mywatchlist/user/base_user.dart';
import 'package:mywatchlist/user/user_anilist_v2.dart';

List<AnilistPersonRef> _refs(Object? v) => v is List
    ? [for (final e in v) AnilistPersonRef.fromJson(e)].whereType<AnilistPersonRef>().toList()
    : const [];

/// The voice actors of [v], every language AniList has (asked without `language`): the
/// Japanese ones first, then the others in AniList's order (`RELEVANCE, ID`), like MAL.
List<AnilistPersonRef> _voices(Object? v) => anilistJapaneseFirst(_refs(v), (p) => p.language);

/// [items] with the Japanese ones ([language] `Japanese`) first, the order kept otherwise.
List<T> anilistJapaneseFirst<T>(List<T> items, String? Function(T) language) {
  bool japanese(T t) => language(t)?.toUpperCase() == 'JAPANESE';
  if (items.length < 2 || items.every(japanese) || !items.any(japanese)) return items;
  return [...items.where(japanese), ...items.where((t) => !japanese(t))];
}

int _int(Object? v) => v is num ? v.toInt() : 0;

String? _strOrNull(Object? v) => v is String && v.trim().isNotEmpty ? v : null;

List<String> _strings(Object? v) =>
    v is List ? [for (final e in v) if (_strOrNull(e) != null) e as String] : const [];

/// A date AniList may know only in part (`year`, `month`, `day` each nullable).
@immutable
class AnilistFuzzyDate {
  final int? year;
  final int? month;
  final int? day;

  const AnilistFuzzyDate({this.year, this.month, this.day});

  static const String fields = '{ year month day }';

  static AnilistFuzzyDate? fromJson(Object? json) {
    if (json is! Map) return null;
    final date = AnilistFuzzyDate(
      year: (json['year'] as num?)?.toInt(),
      month: (json['month'] as num?)?.toInt(),
      day: (json['day'] as num?)?.toInt(),
    );
    return date.isEmpty ? null : date;
  }

  bool get isEmpty => year == null && month == null && day == null;

  @override
  bool operator ==(Object other) =>
      other is AnilistFuzzyDate && other.year == year && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);
}

/// The names of a character or a staff member.
@immutable
class AnilistPersonNames {
  /// The name in the user's preferred form (`userPreferred`).
  final String display;
  final String? full;
  final String? native;
  final List<String> alternative;

  /// Alternative names AniList marks as spoilers: shown only after a tap.
  final List<String> spoiler;

  const AnilistPersonNames({
    required this.display,
    this.full,
    this.native,
    this.alternative = const [],
    this.spoiler = const [],
  });

  static const String fields = '{ userPreferred full native alternative }';
  static const String characterFields = '{ userPreferred full native alternative alternativeSpoiler }';

  factory AnilistPersonNames.fromJson(Object? json) {
    if (json is! Map) return const AnilistPersonNames(display: '');
    final full = _strOrNull(json['full']);
    return AnilistPersonNames(
      display: _strOrNull(json['userPreferred']) ?? full ?? _strOrNull(json['native']) ?? '',
      full: full,
      native: _strOrNull(json['native']),
      alternative: _strings(json['alternative']),
      spoiler: _strings(json['alternativeSpoiler']),
    );
  }
}

/// A character, staff member or studio as a list row shows it.
@immutable
class AnilistPersonRef {
  final int id;
  final String name;
  final String? imageUrl;

  /// The voice actor's language (`languageV2`), when known.
  final String? language;

  /// Favourites count, when the query asked for it.
  final int? favourites;

  const AnilistPersonRef({
    required this.id,
    required this.name,
    this.imageUrl,
    this.language,
    this.favourites,
  });

  /// Whether [language] is Japanese (AniList's `languageV2` is `Japanese`).
  bool get isJapanese => language?.toUpperCase() == 'JAPANESE';

  /// Query fragment: pass the node's name/image selection through [fields].
  static const String fields =
      'id name { userPreferred full native } image { medium } languageV2 favourites';

  /// [fields] for a character node: `Character` has no `languageV2`, and asking it makes
  /// AniList reject the whole request.
  static const String characterFields =
      'id name { userPreferred full native } image { medium } favourites';

  static AnilistPersonRef? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = _int(json['id']);
    if (id == 0) return null;
    final image = json['image'];
    return AnilistPersonRef(
      id: id,
      name: AnilistPersonNames.fromJson(json['name']).display,
      imageUrl: image is Map ? image['medium'] as String? ?? image['large'] as String? : null,
      language: _strOrNull(json['languageV2']),
      favourites: (json['favourites'] as num?)?.toInt(),
    );
  }
}

/// A title as a character, staff or studio page lists it.
@immutable
class AnilistPeopleMedia {
  final int id;

  /// `anime` or `manga`.
  final String category;
  final String title;
  final String? coverUrl;
  final String? format;
  final int? year;
  final String? status;

  /// The signed-in user's list status for it (`mediaListEntry.status`), when on their list.
  final String? listStatus;

  /// AniList's score (0-100, null when not scored yet) and popularity: what a title card shows.
  final int? score;
  final int? popularity;

  const AnilistPeopleMedia({
    required this.id,
    required this.category,
    required this.title,
    this.coverUrl,
    this.format,
    this.year,
    this.status,
    this.listStatus,
    this.score,
    this.popularity,
  });

  static const String fields = '''
    id type format status seasonYear startDate { year } weightedScore popularity
    title { userPreferred } coverImage { large } mediaListEntry { status }
  ''';

  static AnilistPeopleMedia? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = _int(json['id']);
    if (id == 0) return null;
    final title = json['title'];
    final cover = json['coverImage'];
    final entry = json['mediaListEntry'];
    final start = json['startDate'];
    return AnilistPeopleMedia(
      id: id,
      category: json['type'] == 'MANGA' ? 'manga' : 'anime',
      title: title is Map ? (title['userPreferred'] as String? ?? '') : '',
      coverUrl: cover is Map ? cover['large'] as String? : null,
      format: _strOrNull(json['format']),
      year: (json['seasonYear'] as num?)?.toInt() ??
          (start is Map ? (start['year'] as num?)?.toInt() : null),
      status: _strOrNull(json['status']),
      listStatus: entry is Map ? _strOrNull(entry['status']) : null,
      score: switch (json['weightedScore'] ?? json['averageScore']) {
        final num v when v > 0 => v.round(),
        _ => null,
      },
      popularity: (json['popularity'] as num?)?.toInt(),
    );
  }
}

/// One title a character appears in, with its role and voice actors.
@immutable
class AnilistAppearance {
  final AnilistPeopleMedia media;

  /// `MAIN`, `SUPPORTING` or `BACKGROUND`.
  final String? role;
  final List<AnilistPersonRef> voiceActors;

  const AnilistAppearance({required this.media, this.role, this.voiceActors = const []});
}

/// A character a staff member voiced in a title.
@immutable
class AnilistVoiceRole {
  final AnilistPeopleMedia media;
  final String? role;
  final List<AnilistPersonRef> characters;

  const AnilistVoiceRole({required this.media, this.role, this.characters = const []});
}

/// A production role of a staff member in a title (`staffRole`: "Director", "Script"…).
@immutable
class AnilistStaffRole {
  final AnilistPeopleMedia media;
  final String? role;

  const AnilistStaffRole({required this.media, this.role});
}

/// A title a staff member worked on, with every role they had on it.
@immutable
class AnilistStaffCredit {
  final AnilistPeopleMedia media;
  final List<String> roles;

  const AnilistStaffCredit({required this.media, this.roles = const []});

  /// One credit per role row.
  static List<AnilistStaffCredit> ofRoles(List<AnilistStaffRole> roles) => [
        for (final r in roles) AnilistStaffCredit(media: r.media, roles: [if (r.role != null) r.role!]),
      ];

  /// [existing] followed by [more], one credit per title (the roles joined, in order).
  static List<AnilistStaffCredit> merge(List<AnilistStaffCredit> existing, List<AnilistStaffCredit> more) {
    final out = [...existing];
    final byId = {for (var i = 0; i < out.length; i++) out[i].media.id: i};
    for (final c in more) {
      final at = byId[c.media.id];
      if (at == null) {
        byId[c.media.id] = out.length;
        out.add(c);
      } else {
        final roles = [...out[at].roles, for (final r in c.roles) if (!out[at].roles.contains(r)) r];
        out[at] = AnilistStaffCredit(media: out[at].media, roles: roles);
      }
    }
    return out;
  }
}

/// A studio's production, with whether the studio is its main one.
@immutable
class AnilistStudioWork {
  final AnilistPeopleMedia media;
  final bool isMain;

  const AnilistStudioWork({required this.media, this.isMain = false});
}

/// One page of a paged answer.
@immutable
class AnilistPeoplePage<T> {
  final List<T> items;
  final bool hasNext;

  const AnilistPeoplePage(this.items, {this.hasNext = false});
}

/// One "Label: value" line AniList writes at the top of a character or staff description
/// (`__Height:__ 185 cm`): the website shows them as facts, not as text.
@immutable
class AnilistFact {
  final String label;
  final String value;

  /// The value was inside a spoiler (`~!…!~`): shown only after a tap.
  final bool spoiler;

  const AnilistFact(this.label, this.value, {this.spoiler = false});

  @override
  bool operator ==(Object other) =>
      other is AnilistFact && other.label == label && other.value == value && other.spoiler == spoiler;

  @override
  int get hashCode => Object.hash(label, value, spoiler);
}

/// A description (`asHtml: true`) split into its leading fact lines and the rest of the text.
@immutable
class AnilistDescription {
  final List<AnilistFact> facts;

  /// The HTML without the fact lines; null when nothing is left.
  final String? body;

  const AnilistDescription({this.facts = const [], this.body});

  static final RegExp _paragraph = RegExp(r'<p>([\s\S]*?)</p>', caseSensitive: false);
  static final RegExp _br = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final RegExp _fact = RegExp(
    r'^<(strong|b)>\s*([^<:]{1,40}?)\s*:?\s*</\1>\s*:?\s*([\s\S]+)$',
    caseSensitive: false,
  );
  static final RegExp _tags = RegExp(r'<[^>]+>');
  static final RegExp _empty = RegExp(r'^(?:\s|<br\s*/?>|<p>\s*</p>)*$', caseSensitive: false);

  static String _plain(String html) => html
      .replaceAll(_tags, '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ')
      .trim();

  static final RegExp _blocks = RegExp(r'<(?:br\s*/?|/p)>', caseSensitive: false);

  static final RegExp _spoilers =
      RegExp(r"""<span class=['"]markdown_spoiler['"]>[\s\S]*?</span>\s*</span>""", caseSensitive: false);

  /// [html] as plain text (sharing): spoilers left out, paragraphs and line breaks kept as
  /// new lines.
  static String? plainText(String? html) {
    if (html == null) return null;
    final text = _plain(html.replaceAll(_spoilers, '').replaceAll(_blocks, '\n')).replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    return text.isEmpty ? null : text;
  }

  static AnilistFact? _parseLine(String line) {
    final m = _fact.firstMatch(line.trim());
    if (m == null) return null;
    final label = _plain(m.group(2)!);
    final raw = m.group(3)!;
    final value = _plain(raw);
    if (label.isEmpty || value.isEmpty || value.length > 200) return null;
    return AnilistFact(label, value, spoiler: raw.contains('markdown_spoiler'));
  }

  /// Takes the fact lines of the leading paragraphs, the way anilist.co does; the text after
  /// the first line that is not a fact stays as it was.
  factory AnilistDescription.parse(String? html) {
    if (html == null || html.trim().isEmpty) return const AnilistDescription();
    final facts = <AnilistFact>[];
    var rest = html.trimLeft();
    while (true) {
      final m = _paragraph.matchAsPrefix(rest);
      if (m == null) break;
      final lines = m.group(1)!.split(_br);
      var taken = 0;
      for (final line in lines) {
        if (line.trim().isEmpty) {
          taken++;
          continue;
        }
        final fact = _parseLine(line);
        if (fact == null) break;
        facts.add(fact);
        taken++;
      }
      if (taken == lines.length) {
        rest = rest.substring(m.end).trimLeft();
        continue;
      }
      if (taken > 0) {
        rest = '<p>${lines.sublist(taken).join('<br>').trimLeft()}</p>${rest.substring(m.end)}';
      }
      break;
    }
    return AnilistDescription(facts: facts, body: _empty.hasMatch(rest) ? null : rest);
  }
}

/// A character of a title's full cast: role, favourites and every voice actor (Japanese first).
@immutable
class AnilistCastMember {
  final AnilistPersonRef character;

  /// `MAIN`, `SUPPORTING` or `BACKGROUND`.
  final String? role;
  final List<AnilistPersonRef> voiceActors;

  const AnilistCastMember({required this.character, this.role, this.voiceActors = const []});
}

/// A staff member of a title's full staff, with every role they had on it.
@immutable
class AnilistCrewMember {
  final AnilistPersonRef person;
  final List<String> roles;

  const AnilistCrewMember({required this.person, this.roles = const []});
}

/// The first screen of a character page: the character, and the first page of its anime
/// (voice actors in Japanese) and manga, in one request.
@immutable
class AnilistCharacterBundle {
  final AnilistCharacterDetail detail;
  final AnilistPeoplePage<AnilistAppearance> anime;
  final AnilistPeoplePage<AnilistAppearance> manga;

  const AnilistCharacterBundle(this.detail, {required this.anime, required this.manga});
}

/// The first screen of a staff page: the person, their first voice roles and production
/// credits, in one request.
@immutable
class AnilistStaffBundle {
  final AnilistStaffDetail detail;
  final AnilistPeoplePage<AnilistVoiceRole> voiceRoles;
  final AnilistPeoplePage<AnilistStaffRole> staffRoles;

  const AnilistStaffBundle(this.detail, {required this.voiceRoles, required this.staffRoles});
}

/// The first screen of a studio page: the studio and its first titles, in one request.
@immutable
class AnilistStudioBundle {
  final AnilistStudioDetail detail;
  final AnilistPeoplePage<AnilistStudioWork> works;

  const AnilistStudioBundle(this.detail, {required this.works});
}

@immutable
class AnilistCharacterDetail {
  final int id;
  final AnilistPersonNames names;
  final String? imageUrl;

  /// HTML (`asHtml: true`), spoilers as AniList's spoiler markup.
  final String? descriptionHtml;
  final String? gender;
  final String? age;
  final String? bloodType;
  final AnilistFuzzyDate? birthday;
  final int favourites;
  final bool isFavourite;

  /// [descriptionHtml] split into its facts (height, affiliation…) and its text.
  final AnilistDescription description;

  const AnilistCharacterDetail({
    required this.id,
    required this.names,
    this.imageUrl,
    this.descriptionHtml,
    this.description = const AnilistDescription(),
    this.gender,
    this.age,
    this.bloodType,
    this.birthday,
    this.favourites = 0,
    this.isFavourite = false,
  });

  AnilistCharacterDetail copyWith({bool? isFavourite, int? favourites}) => AnilistCharacterDetail(
        id: id,
        names: names,
        imageUrl: imageUrl,
        descriptionHtml: descriptionHtml,
        gender: gender,
        age: age,
        bloodType: bloodType,
        birthday: birthday,
        favourites: favourites ?? this.favourites,
        isFavourite: isFavourite ?? this.isFavourite,
        description: description,
      );

  static AnilistCharacterDetail? fromJson(Object? json) {
    if (json is! Map) return null;
    final image = json['image'];
    final html = _strOrNull(json['description']);
    return AnilistCharacterDetail(
      id: _int(json['id']),
      names: AnilistPersonNames.fromJson(json['name']),
      imageUrl: image is Map ? image['large'] as String? : null,
      descriptionHtml: html,
      description: AnilistDescription.parse(html),
      gender: _strOrNull(json['gender']),
      age: _strOrNull(json['age']),
      bloodType: _strOrNull(json['bloodType']),
      birthday: AnilistFuzzyDate.fromJson(json['dateOfBirth']),
      favourites: _int(json['favourites']),
      isFavourite: json['isFavourite'] == true,
    );
  }
}

@immutable
class AnilistStaffDetail {
  final int id;
  final AnilistPersonNames names;
  final String? imageUrl;
  final String? descriptionHtml;
  final String? language;
  final List<String> occupations;
  final String? gender;
  final int? age;
  final String? bloodType;
  final AnilistFuzzyDate? birthday;
  final AnilistFuzzyDate? death;

  /// One year (still active from then) or two (from, to).
  final List<int> yearsActive;
  final String? homeTown;
  final int favourites;
  final bool isFavourite;

  /// [descriptionHtml] split into its facts and its text.
  final AnilistDescription description;

  const AnilistStaffDetail({
    required this.id,
    required this.names,
    this.imageUrl,
    this.descriptionHtml,
    this.description = const AnilistDescription(),
    this.language,
    this.occupations = const [],
    this.gender,
    this.age,
    this.bloodType,
    this.birthday,
    this.death,
    this.yearsActive = const [],
    this.homeTown,
    this.favourites = 0,
    this.isFavourite = false,
  });

  AnilistStaffDetail copyWith({bool? isFavourite, int? favourites}) => AnilistStaffDetail(
        id: id,
        names: names,
        imageUrl: imageUrl,
        descriptionHtml: descriptionHtml,
        language: language,
        occupations: occupations,
        gender: gender,
        age: age,
        bloodType: bloodType,
        birthday: birthday,
        death: death,
        yearsActive: yearsActive,
        homeTown: homeTown,
        favourites: favourites ?? this.favourites,
        isFavourite: isFavourite ?? this.isFavourite,
        description: description,
      );

  static AnilistStaffDetail? fromJson(Object? json) {
    if (json is! Map) return null;
    final image = json['image'];
    final years = json['yearsActive'];
    final html = _strOrNull(json['description']);
    return AnilistStaffDetail(
      id: _int(json['id']),
      names: AnilistPersonNames.fromJson(json['name']),
      imageUrl: image is Map ? image['large'] as String? : null,
      descriptionHtml: html,
      description: AnilistDescription.parse(html),
      language: _strOrNull(json['languageV2']),
      occupations: _strings(json['primaryOccupations']),
      gender: _strOrNull(json['gender']),
      age: (json['age'] as num?)?.toInt(),
      bloodType: _strOrNull(json['bloodType']),
      birthday: AnilistFuzzyDate.fromJson(json['dateOfBirth']),
      death: AnilistFuzzyDate.fromJson(json['dateOfDeath']),
      yearsActive: years is List ? [for (final y in years) if (y is num) y.toInt()] : const [],
      homeTown: _strOrNull(json['homeTown']),
      favourites: _int(json['favourites']),
      isFavourite: json['isFavourite'] == true,
    );
  }
}

@immutable
class AnilistStudioDetail {
  final int id;
  final String name;
  final bool isAnimationStudio;
  final int favourites;
  final bool isFavourite;

  const AnilistStudioDetail({
    required this.id,
    required this.name,
    this.isAnimationStudio = true,
    this.favourites = 0,
    this.isFavourite = false,
  });

  AnilistStudioDetail copyWith({bool? isFavourite, int? favourites}) => AnilistStudioDetail(
        id: id,
        name: name,
        isAnimationStudio: isAnimationStudio,
        favourites: favourites ?? this.favourites,
        isFavourite: isFavourite ?? this.isFavourite,
      );

  static AnilistStudioDetail? fromJson(Object? json) {
    if (json is! Map) return null;
    return AnilistStudioDetail(
      id: _int(json['id']),
      name: json['name'] as String? ?? '',
      isAnimationStudio: json['isAnimationStudio'] != false,
      favourites: _int(json['favourites']),
      isFavourite: json['isFavourite'] == true,
    );
  }
}

/// How the titles of a character, a staff member or a studio are sorted (`MediaSort`).
enum AnilistPeopleSort {
  popularity('POPULARITY_DESC'),
  startDate('START_DATE_DESC'),
  oldest('START_DATE'),
  score('SCORE_DESC'),
  favourites('FAVOURITES_DESC'),
  title('TITLE_ROMAJI');

  const AnilistPeopleSort(this.value);
  final String value;

  /// A date order: titles without a date are moved after the dated ones of a page.
  bool get byDate => this == startDate || this == oldest;
}

/// AniList's characters, staff and studios: the three people pages, a title's full cast and
/// staff, their favourite toggles and the home loaders (birthdays today, most favourited).
/// Reads carry the token when an account is signed in (`isFavourite`, `mediaListEntry` and
/// the "on my list" filter need it). A page's first screen is one request (aliases).
class AnilistPeopleService {
  AnilistPeopleService({AnilistGraphql? client, AnilistActions? actions, bool? signedIn, AnilistDiskCache? disk})
      : _client = client,
        _actions = actions,
        _signedIn = signedIn,
        _disk = disk;

  /// The service every page uses; tests replace it.
  static AnilistPeopleService instance = AnilistPeopleService();

  /// Rows a media page asks for.
  static const int pageSize = 25;

  final AnilistGraphql? _client;
  final AnilistActions? _actions;
  final bool? _signedIn;
  AnilistGraphql get _gql => _client ?? AnilistGraphql.instance;
  AnilistActions get _write => _actions ?? AnilistActions.instance;

  bool get signedIn => _signedIn ?? UserAnilistV2.instance.status == AuthStatus.AUTHENTICATED;

  /// How long the first screen of a character, staff or studio page is kept: opening the same
  /// page again within it asks nothing (the next pages are asked on scroll only).
  static const Duration keepPagesFor = Duration(minutes: 30);

  // Per service (each memo has its own keys); a page answer holds the user's list statuses,
  // so the key carries the account.
  final SessionMemo<AnilistCharacterBundle> _characters = SessionMemo(keepFor: keepPagesFor);
  final SessionMemo<AnilistStaffBundle> _staff = SessionMemo(keepFor: keepPagesFor);
  final SessionMemo<AnilistStudioBundle> _studios = SessionMemo(keepFor: keepPagesFor);

  String _pageKey(int id) =>
      '$id|${signedIn ? 'u:${(UserAnilistV2.instance.username ?? '').toLowerCase()}' : 'anon'}';

  /// Forgets every kept page (account change, tests).
  void clearPages() {
    _characters.clear();
    _staff.clear();
    _studios.clear();
    unawaited(_store.forgetPrefix('people:'));
  }

  Future<Map<String, dynamic>> _read(String query, Map<String, dynamic> variables) {
    requests++;
    return _gql.query(query, variables: variables, auth: signedIn);
  }

  final AnilistDiskCache? _disk;
  AnilistDiskCache get _store => _disk ?? AnilistDiskCache.instance;

  /// Requests this service sent (tests, diagnostics).
  int requests = 0;

  /// The first screen of a [kind] page: AniList's raw answer saved on the device
  /// [keepPagesFor] (per account, like the memory copy), else a request. [force] asks again.
  Future<Map<String, dynamic>> _readPage(
      String kind, String root, int id, bool force, String query, Map<String, dynamic> variables) async {
    final read = await _store.rawOr(
      'people:$kind:${_pageKey(id)}',
      maxAge: keepPagesFor,
      force: force,
      keep: (json) => json is Map && json[root] is Map,
      fetch: () => _read(query, variables),
    );
    final json = read.json;
    return json is Map<String, dynamic> ? json : const {};
  }

  static bool _hasNext(Object? page) {
    if (page is! Map) return false;
    final info = page['pageInfo'];
    return info is Map && info['hasNextPage'] == true;
  }

  static List<Map> _edges(Object? connection) {
    if (connection is! Map) return const [];
    final edges = connection['edges'];
    return edges is List ? [for (final e in edges) if (e is Map) e] : const [];
  }

  static List<T> _undatedLast<T>(List<T> items, AnilistPeopleMedia Function(T) media) {
    final dated = [for (final i in items) if (media(i).year != null) i];
    if (dated.length == items.length) return items;
    return [...dated, for (final i in items) if (media(i).year == null) i];
  }

  // ---------------------------------------------------------------- character

  static const String _characterFields = '''
    id name ${AnilistPersonNames.characterFields} image { large }
    description(asHtml: true) gender age bloodType dateOfBirth ${AnilistFuzzyDate.fields}
    favourites isFavourite
  ''';

  /// The titles of a character; an anime's voice actors in every language (no `language`
  /// argument: AniList then gives them all, each with its `languageV2`).
  static String _characterMediaSelection({required bool anime}) => '''
    pageInfo { hasNextPage }
    edges { characterRole node { ${AnilistPeopleMedia.fields} }
      ${anime ? 'voiceActors(sort: [RELEVANCE, ID]) { ${AnilistPersonRef.fields} }' : ''} }
  ''';

  static AnilistPeoplePage<AnilistAppearance> _appearances(Object? media) {
    final items = <AnilistAppearance>[];
    for (final edge in _edges(media)) {
      final node = AnilistPeopleMedia.fromJson(edge['node']);
      if (node == null) continue;
      items.add(AnilistAppearance(
        media: node,
        role: _strOrNull(edge['characterRole']),
        voiceActors: _voices(edge['voiceActors']),
      ));
    }
    return AnilistPeoplePage(items, hasNext: _hasNext(media));
  }

  Future<AnilistCharacterDetail> character(int id) async {
    final data = await _read('''
      query (\$id: Int) { Character(id: \$id) { $_characterFields } }
    ''', {'id': id});
    return AnilistCharacterDetail.fromJson(data['Character']) ??
        (throw const AnilistError(404, 'Character not found'));
  }

  /// The character and the first page of its anime (most popular first, voice actors in
  /// every language) and manga: the whole first screen of the page in one request.
  Future<AnilistCharacterBundle> characterPage(int id, {bool force = false}) =>
      _characters.get(_pageKey(id), () => _characterPage(id, force: force), force: force);

  Future<AnilistCharacterBundle> _characterPage(int id, {bool force = false}) async {
    final data = await _readPage('character', 'Character', id, force, '''
      query (\$id: Int, \$perPage: Int) {
        Character(id: \$id) {
          $_characterFields
          anime: media(page: 1, perPage: \$perPage, type: ANIME, sort: [POPULARITY_DESC]) {
            ${_characterMediaSelection(anime: true)}
          }
          manga: media(page: 1, perPage: \$perPage, type: MANGA, sort: [POPULARITY_DESC]) {
            ${_characterMediaSelection(anime: false)}
          }
        }
      }
    ''', {'id': id, 'perPage': pageSize});
    final json = data['Character'];
    final detail = AnilistCharacterDetail.fromJson(json) ??
        (throw const AnilistError(404, 'Character not found'));
    return AnilistCharacterBundle(
      detail,
      anime: _appearances((json as Map)['anime']),
      manga: _appearances(json['manga']),
    );
  }

  /// The titles of the character of [type] (`ANIME` | `MANGA`) with the voice actors in
  /// every language (manga has none).
  Future<AnilistPeoplePage<AnilistAppearance>> characterMedia(
    int id, {
    required String type,
    int page = 1,
    AnilistPeopleSort sort = AnilistPeopleSort.popularity,
    bool onList = false,
  }) async {
    final anime = type == 'ANIME';
    final data = await _read('''
      query (\$id: Int, \$page: Int, \$perPage: Int, \$type: MediaType,
          \$sort: [MediaSort], \$onList: Boolean) {
        Character(id: \$id) {
          media(page: \$page, perPage: \$perPage, type: \$type, sort: \$sort, onList: \$onList) {
            ${_characterMediaSelection(anime: anime)}
          }
        }
      }
    ''', {
      'id': id,
      'page': page,
      'perPage': pageSize,
      'type': type,
      'sort': [sort.value],
      'onList': onList ? true : null,
    });
    final result = _appearances((data['Character'] as Map?)?['media']);
    return sort.byDate
        ? AnilistPeoplePage(_undatedLast(result.items, (a) => a.media), hasNext: result.hasNext)
        : result;
  }

  // ---------------------------------------------------------------- staff

  static const String _staffFields = '''
    id name ${AnilistPersonNames.fields} languageV2 image { large }
    description(asHtml: true) primaryOccupations gender age bloodType
    dateOfBirth ${AnilistFuzzyDate.fields} dateOfDeath ${AnilistFuzzyDate.fields}
    yearsActive homeTown favourites isFavourite
  ''';

  static const String _voiceSelection = '''
    pageInfo { hasNextPage }
    edges {
      characterRole
      node { ${AnilistPeopleMedia.fields} }
      characters { ${AnilistPersonRef.characterFields} }
    }
  ''';

  static const String _rolesSelection = '''
    pageInfo { hasNextPage }
    edges { staffRole node { ${AnilistPeopleMedia.fields} } }
  ''';

  static AnilistPeoplePage<AnilistVoiceRole> _voiceRoles(Object? media) {
    final items = <AnilistVoiceRole>[];
    for (final edge in _edges(media)) {
      final node = AnilistPeopleMedia.fromJson(edge['node']);
      if (node == null) continue;
      items.add(AnilistVoiceRole(
        media: node,
        role: _strOrNull(edge['characterRole']),
        characters: _refs(edge['characters']),
      ));
    }
    return AnilistPeoplePage(items, hasNext: _hasNext(media));
  }

  static AnilistPeoplePage<AnilistStaffRole> _staffRoles(Object? media) {
    final items = <AnilistStaffRole>[];
    for (final edge in _edges(media)) {
      final node = AnilistPeopleMedia.fromJson(edge['node']);
      if (node == null) continue;
      items.add(AnilistStaffRole(media: node, role: _strOrNull(edge['staffRole'])));
    }
    return AnilistPeoplePage(items, hasNext: _hasNext(media));
  }

  Future<AnilistStaffDetail> staff(int id) async {
    final data = await _read('''
      query (\$id: Int) { Staff(id: \$id) { $_staffFields } }
    ''', {'id': id});
    return AnilistStaffDetail.fromJson(data['Staff']) ??
        (throw const AnilistError(404, 'Staff not found'));
  }

  /// The staff member and the first page of their voice roles and production credits (the
  /// newest first): the whole first screen of the page in one request.
  Future<AnilistStaffBundle> staffPage(int id, {bool force = false}) =>
      _staff.get(_pageKey(id), () => _staffPage(id, force: force), force: force);

  Future<AnilistStaffBundle> _staffPage(int id, {bool force = false}) async {
    final data = await _readPage('staff', 'Staff', id, force, '''
      query (\$id: Int, \$perPage: Int) {
        Staff(id: \$id) {
          $_staffFields
          voice: characterMedia(page: 1, perPage: \$perPage, sort: [START_DATE_DESC]) { $_voiceSelection }
          production: staffMedia(page: 1, perPage: \$perPage, sort: [START_DATE_DESC]) { $_rolesSelection }
        }
      }
    ''', {'id': id, 'perPage': pageSize});
    final json = data['Staff'];
    final detail = AnilistStaffDetail.fromJson(json) ??
        (throw const AnilistError(404, 'Staff not found'));
    final voice = _voiceRoles((json as Map)['voice']);
    final production = _staffRoles(json['production']);
    return AnilistStaffBundle(
      detail,
      voiceRoles: AnilistPeoplePage(_undatedLast(voice.items, (r) => r.media), hasNext: voice.hasNext),
      staffRoles:
          AnilistPeoplePage(_undatedLast(production.items, (r) => r.media), hasNext: production.hasNext),
    );
  }

  /// The characters the staff member voiced, one row per title.
  Future<AnilistPeoplePage<AnilistVoiceRole>> staffVoiceRoles(
    int id, {
    int page = 1,
    AnilistPeopleSort sort = AnilistPeopleSort.startDate,
    bool onList = false,
  }) async {
    final data = await _read('''
      query (\$id: Int, \$page: Int, \$perPage: Int, \$sort: [MediaSort], \$onList: Boolean) {
        Staff(id: \$id) {
          characterMedia(page: \$page, perPage: \$perPage, sort: \$sort, onList: \$onList) {
            $_voiceSelection
          }
        }
      }
    ''', {
      'id': id,
      'page': page,
      'perPage': pageSize,
      'sort': [sort.value],
      'onList': onList ? true : null,
    });
    final result = _voiceRoles((data['Staff'] as Map?)?['characterMedia']);
    return sort.byDate
        ? AnilistPeoplePage(_undatedLast(result.items, (r) => r.media), hasNext: result.hasNext)
        : result;
  }

  /// The production roles of the staff member; [type] (`ANIME` | `MANGA`) keeps one kind.
  Future<AnilistPeoplePage<AnilistStaffRole>> staffRoles(
    int id, {
    int page = 1,
    AnilistPeopleSort sort = AnilistPeopleSort.startDate,
    bool onList = false,
    String? type,
  }) async {
    final data = await _read('''
      query (\$id: Int, \$page: Int, \$perPage: Int, \$sort: [MediaSort], \$onList: Boolean,
          \$type: MediaType) {
        Staff(id: \$id) {
          staffMedia(page: \$page, perPage: \$perPage, sort: \$sort, onList: \$onList, type: \$type) {
            $_rolesSelection
          }
        }
      }
    ''', {
      'id': id,
      'page': page,
      'perPage': pageSize,
      'sort': [sort.value],
      'onList': onList ? true : null,
      'type': type,
    });
    final result = _staffRoles((data['Staff'] as Map?)?['staffMedia']);
    return sort.byDate
        ? AnilistPeoplePage(_undatedLast(result.items, (r) => r.media), hasNext: result.hasNext)
        : result;
  }

  // ---------------------------------------------------------------- studio

  static const String _studioFields = 'id name isAnimationStudio favourites isFavourite';

  static const String _worksSelection = '''
    pageInfo { hasNextPage }
    edges { isMainStudio node { ${AnilistPeopleMedia.fields} } }
  ''';

  static AnilistPeoplePage<AnilistStudioWork> _works(Object? media, AnilistPeopleSort sort) {
    final items = <AnilistStudioWork>[];
    for (final edge in _edges(media)) {
      final node = AnilistPeopleMedia.fromJson(edge['node']);
      if (node == null) continue;
      items.add(AnilistStudioWork(media: node, isMain: edge['isMainStudio'] == true));
    }
    return AnilistPeoplePage(
      sort.byDate ? _undatedLast(items, (w) => w.media) : items,
      hasNext: _hasNext(media),
    );
  }

  Future<AnilistStudioDetail> studio(int id) async {
    final data = await _read(
      'query (\$id: Int) { Studio(id: \$id) { $_studioFields } }',
      {'id': id},
    );
    return AnilistStudioDetail.fromJson(data['Studio']) ??
        (throw const AnilistError(404, 'Studio not found'));
  }

  /// The studio and the first page of its titles (the newest first), in one request.
  Future<AnilistStudioBundle> studioPage(int id, {bool force = false}) =>
      _studios.get(_pageKey(id), () => _studioPage(id, force: force), force: force);

  Future<AnilistStudioBundle> _studioPage(int id, {bool force = false}) async {
    final data = await _readPage('studio', 'Studio', id, force, '''
      query (\$id: Int, \$perPage: Int) {
        Studio(id: \$id) {
          $_studioFields
          works: media(page: 1, perPage: \$perPage, sort: [START_DATE_DESC]) { $_worksSelection }
        }
      }
    ''', {'id': id, 'perPage': pageSize});
    final json = data['Studio'];
    final detail = AnilistStudioDetail.fromJson(json) ??
        (throw const AnilistError(404, 'Studio not found'));
    return AnilistStudioBundle(detail, works: _works((json as Map)['works'], AnilistPeopleSort.startDate));
  }

  /// The productions of the studio. [mainOnly] keeps the titles it is the main studio of;
  /// [isMain] false keeps the others. AniList's `START_DATE_DESC` puts undated titles first:
  /// they are moved after the dated ones of the page.
  Future<AnilistPeoplePage<AnilistStudioWork>> studioMedia(
    int id, {
    int page = 1,
    AnilistPeopleSort sort = AnilistPeopleSort.startDate,
    bool mainOnly = false,
    bool? isMain,
    bool onList = false,
  }) async {
    final data = await _read('''
      query (\$id: Int, \$page: Int, \$perPage: Int, \$sort: [MediaSort], \$isMain: Boolean,
          \$onList: Boolean) {
        Studio(id: \$id) {
          media(page: \$page, perPage: \$perPage, sort: \$sort, isMain: \$isMain, onList: \$onList) {
            $_worksSelection
          }
        }
      }
    ''', {
      'id': id,
      'page': page,
      'perPage': pageSize,
      'sort': [sort.value],
      'isMain': mainOnly ? true : isMain,
      'onList': onList ? true : null,
    });
    return _works((data['Studio'] as Map?)?['media'], sort);
  }

  // ---------------------------------------------------------------- title cast and staff

  /// A page of the characters of title [mediaId] (main ones first) with all their voice
  /// actors (no `language` argument: every language, Japanese first).
  Future<AnilistPeoplePage<AnilistCastMember>> mediaCharacters(
    int mediaId, {
    int page = 1,
  }) async {
    final data = await _read('''
      query (\$id: Int, \$page: Int, \$perPage: Int) {
        Media(id: \$id) {
          characters(page: \$page, perPage: \$perPage, sort: [ROLE, RELEVANCE, ID]) {
            pageInfo { hasNextPage }
            edges {
              role
              node { ${AnilistPersonRef.characterFields} }
              voiceActors(sort: [RELEVANCE, ID]) { ${AnilistPersonRef.fields} }
            }
          }
        }
      }
    ''', {'id': mediaId, 'page': page, 'perPage': pageSize});
    final connection = (data['Media'] as Map?)?['characters'];
    final items = <AnilistCastMember>[];
    for (final edge in _edges(connection)) {
      final character = AnilistPersonRef.fromJson(edge['node']);
      if (character == null) continue;
      items.add(AnilistCastMember(
        character: character,
        role: _strOrNull(edge['role']),
        voiceActors: _voices(edge['voiceActors']),
      ));
    }
    return AnilistPeoplePage(items, hasNext: _hasNext(connection));
  }

  /// A page of the staff of title [mediaId]; a person with several roles on the page is one
  /// row with every role ([mergeCrew] joins the rows of several pages).
  Future<AnilistPeoplePage<AnilistCrewMember>> mediaStaff(int mediaId, {int page = 1}) async {
    final data = await _read('''
      query (\$id: Int, \$page: Int, \$perPage: Int) {
        Media(id: \$id) {
          staff(page: \$page, perPage: \$perPage, sort: [RELEVANCE, ID]) {
            pageInfo { hasNextPage }
            edges { role node { ${AnilistPersonRef.fields} } }
          }
        }
      }
    ''', {'id': mediaId, 'page': page, 'perPage': pageSize});
    final connection = (data['Media'] as Map?)?['staff'];
    final rows = <AnilistCrewMember>[];
    for (final edge in _edges(connection)) {
      final person = AnilistPersonRef.fromJson(edge['node']);
      if (person == null) continue;
      final role = _strOrNull(edge['role']);
      rows.add(AnilistCrewMember(person: person, roles: [if (role != null) role]));
    }
    return AnilistPeoplePage(mergeCrew(const [], rows), hasNext: _hasNext(connection));
  }

  /// [existing] followed by [more], one row per person (their roles joined, in order).
  static List<AnilistCrewMember> mergeCrew(List<AnilistCrewMember> existing, List<AnilistCrewMember> more) {
    final byId = <int, int>{};
    final out = <AnilistCrewMember>[];
    for (final row in [...existing, ...more]) {
      final at = byId[row.person.id];
      if (at == null) {
        byId[row.person.id] = out.length;
        out.add(row);
      } else {
        final roles = [...out[at].roles, for (final r in row.roles) if (!out[at].roles.contains(r)) r];
        out[at] = AnilistCrewMember(person: out[at].person, roles: roles);
      }
    }
    return out;
  }

  // ---------------------------------------------------------------- favourites

  /// Adds the item to the favourites, or removes it (the caller flips what it shows).
  /// The page kept for the item is dropped, so it shows the new state when opened again.
  Future<void> toggleFavourite(AnilistFavouriteKind kind, int id) async {
    await _write.toggleFavourite(kind, id);
    switch (kind) {
      case AnilistFavouriteKind.character:
        _characters.forget(_pageKey(id));
        unawaited(_store.forget('people:character:${_pageKey(id)}'));
      case AnilistFavouriteKind.staff:
        _staff.forget(_pageKey(id));
        unawaited(_store.forget('people:staff:${_pageKey(id)}'));
      case AnilistFavouriteKind.studio:
        _studios.forget(_pageKey(id));
        unawaited(_store.forget('people:studio:${_pageKey(id)}'));
      default:
        break;
    }
  }

  // ---------------------------------------------------------------- home loaders

  Future<AnilistPeoplePage<AnilistPersonRef>> _people(
    String field,
    String args,
    int page,
    int perPage,
  ) async {
    final data = await _read('''
      query (\$page: Int, \$perPage: Int) {
        Page(page: \$page, perPage: \$perPage) {
          pageInfo { hasNextPage }
          $field($args) { ${field == 'characters' ? AnilistPersonRef.characterFields : AnilistPersonRef.fields} }
        }
      }
    ''', {'page': page, 'perPage': perPage});
    final result = data['Page'];
    final rows = result is Map ? result[field] : null;
    return AnilistPeoplePage(
      _refs(rows),
      hasNext: _hasNext(result),
    );
  }

  /// Characters born today, the most favourited first (home row).
  Future<AnilistPeoplePage<AnilistPersonRef>> birthdayCharacters({int page = 1, int perPage = 20}) =>
      _people('characters', 'isBirthday: true, sort: FAVOURITES_DESC', page, perPage);

  /// Staff born today, the most favourited first (home row).
  Future<AnilistPeoplePage<AnilistPersonRef>> birthdayStaff({int page = 1, int perPage = 20}) =>
      _people('staff', 'isBirthday: true, sort: FAVOURITES_DESC', page, perPage);

  /// The most favourited characters of all time.
  Future<AnilistPeoplePage<AnilistPersonRef>> topCharacters({int page = 1, int perPage = 20}) =>
      _people('characters', 'sort: FAVOURITES_DESC', page, perPage);

  /// The most favourited staff of all time.
  Future<AnilistPeoplePage<AnilistPersonRef>> topStaff({int page = 1, int perPage = 20}) =>
      _people('staff', 'sort: FAVOURITES_DESC', page, perPage);
}
