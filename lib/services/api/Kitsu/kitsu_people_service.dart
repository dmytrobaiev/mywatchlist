import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cast_jsonapi.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart' show KitsuDocument, kitsuAttrs;
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/user/user_manager.dart';

// =============================================================================
// Parsing helpers
// =============================================================================

Map<String, dynamic>? _map(Object? v) => v is Map<String, dynamic> ? v : null;

String? _str(Object? v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

int? _int(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);

double? _dbl(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

List<Map<String, dynamic>> _nodes(Object? connection) {
  final nodes = _map(connection)?['nodes'];
  return nodes is List ? [for (final n in nodes) if (n is Map<String, dynamic>) n] : const [];
}

/// The small view of a GraphQL `Image` (`views(names: ["small"])`), else the original.
String? _imageUrl(Object? image) {
  final m = _map(image);
  if (m == null) return null;
  final views = m['views'];
  if (views is List) {
    for (final v in views) {
      final url = _str(_map(v)?['url']);
      if (url != null) return url;
    }
  }
  return _str(_map(m['original'])?['url']);
}

/// The first text of a locale map (`{"en": "..."}`), English first.
String? _localized(Object? v) {
  final m = _map(v);
  if (m == null) return null;
  final en = _str(m['en']);
  if (en != null) return en;
  for (final value in m.values) {
    final s = _str(value);
    if (s != null) return s;
  }
  return null;
}

// =============================================================================
// Models
// =============================================================================

/// A title of a people page (an appearance, a voice role, a credit, a company's work).
@immutable
class KitsuPeopleMedia {
  final KitsuMediaKind kind;
  final String id;
  final String? slug;
  final String title;
  final String? posterUrl;

  /// Kitsu's subtype (`TV`, `MOVIE`, `manga`, `novel`…).
  final String? subtype;

  /// `YYYY-MM-DD`, when known.
  final String? startDate;

  /// Kitsu's approval, 0-100.
  final int? score;
  final int? members;

  /// Episodes or chapters, 0 when unknown.
  final int total;

  const KitsuPeopleMedia({
    required this.kind,
    required this.id,
    required this.title,
    this.slug,
    this.posterUrl,
    this.subtype,
    this.startDate,
    this.score,
    this.members,
    this.total = 0,
  });

  bool get isAnime => kind == KitsuMediaKind.anime;
  String get category => isAnime ? 'anime' : 'manga';
  int get intId => int.tryParse(id) ?? 0;

  int? get year => startDate == null || startDate!.length < 4 ? null : int.tryParse(startDate!.substring(0, 4));

  /// A title of a GraphQL answer (`__typename`, `titles`, `posterImage`…); null for anything else.
  static KitsuPeopleMedia? fromGraphql(Object? json) {
    final m = _map(json);
    final id = _str(m?['id']);
    final type = _str(m?['__typename']);
    if (m == null || id == null || (type != 'Anime' && type != 'Manga')) return null;
    final anime = type == 'Anime';
    final rating = _dbl(m['averageRating']);
    return KitsuPeopleMedia(
      kind: anime ? KitsuMediaKind.anime : KitsuMediaKind.manga,
      id: id,
      slug: _str(m['slug']),
      title: _str(_map(m['titles'])?['canonical']) ?? '',
      posterUrl: _imageUrl(m['posterImage']),
      subtype: _str(m['subtype']),
      startDate: _str(m['startDate']),
      score: rating == null || rating <= 0 ? null : rating.round(),
      members: _int(m['userCount']),
      total: _int(anime ? m['episodeCount'] : m['chapterCount']) ?? 0,
    );
  }

  /// A title of a JSON:API answer (`anime` or `manga` resource); null for anything else.
  static KitsuPeopleMedia? fromResource(Map<String, dynamic>? resource) {
    if (resource == null) return null;
    final type = resource['type'];
    final id = _str(resource['id']);
    if (id == null || (type != 'anime' && type != 'manga')) return null;
    final a = kitsuAttrs(resource);
    final anime = type == 'anime';
    final poster = _map(a['posterImage']);
    final rating = _dbl(a['averageRating']);
    return KitsuPeopleMedia(
      kind: anime ? KitsuMediaKind.anime : KitsuMediaKind.manga,
      id: id,
      slug: _str(a['slug']),
      title: _str(a['canonicalTitle']) ?? '',
      posterUrl: _str(poster?['small']) ?? _str(poster?['medium']) ?? _str(poster?['original']),
      subtype: _str(a['subtype']),
      startDate: _str(a['startDate']),
      score: rating == null || rating <= 0 ? null : rating.round(),
      members: _int(a['userCount']),
      total: _int(anime ? a['episodeCount'] : a['chapterCount']) ?? 0,
    );
  }
}

/// A character or a person in a row (a voice actor, a character voiced).
@immutable
class KitsuPeopleRef {
  final String id;
  final String name;
  final String? imageUrl;

  /// The dub language of a voice (`ja_jp`, `en`…).
  final String? locale;

  const KitsuPeopleRef({required this.id, required this.name, this.imageUrl, this.locale});

  bool get isJapanese => locale == null || locale!.toLowerCase().startsWith('ja');
}

/// The names of a character or a person ([TitlesList]).
@immutable
class KitsuPeopleNames {
  final String display;
  final String? original;
  final String? romanized;
  final List<String> alternatives;

  /// The name in each language (`ja_jp` → `エレン`), without the ones equal to [display].
  final Map<String, String> localized;

  const KitsuPeopleNames({
    required this.display,
    this.original,
    this.romanized,
    this.alternatives = const [],
    this.localized = const {},
  });

  /// [display] is what the page calls it (the canonical name of a character, the `name` of a
  /// person: Kitsu fills a person's `names.canonical` with a locale code).
  static KitsuPeopleNames parse(Object? json, {required String display}) {
    final m = _map(json);
    final localized = <String, String>{};
    final map = _map(m?['localized']);
    if (map != null) {
      for (final e in map.entries) {
        final v = _str(e.value);
        if (v != null && v != display) localized[e.key] = v;
      }
    }
    final original = _str(m?['original']);
    final romanized = _str(m?['romanized']);
    final seen = <String>{display, ...localized.values, if (original != null) original, if (romanized != null) romanized};
    final alternatives = <String>[];
    final alt = m?['alternatives'];
    if (alt is List) {
      for (final a in alt) {
        final s = _str(a);
        if (s != null && seen.add(s)) alternatives.add(s);
      }
    }
    return KitsuPeopleNames(
      display: display,
      original: original == display ? null : original,
      romanized: romanized == display || romanized == original ? null : romanized,
      alternatives: alternatives,
      localized: localized,
    );
  }
}

/// One page of a long list, and where the next one starts.
@immutable
class KitsuPeopleChunk<T> {
  final List<T> items;
  final int? total;
  final bool hasNext;
  final String? endCursor;

  const KitsuPeopleChunk(this.items, {this.total, this.hasNext = false, this.endCursor});

  static KitsuPeopleChunk<T> parse<T>(Object? connection, T? Function(Map<String, dynamic>) node) {
    final m = _map(connection);
    final info = _map(m?['pageInfo']);
    return KitsuPeopleChunk<T>(
      [
        for (final n in _nodes(m))
          if (node(n) case final T v) v,
      ],
      total: _int(m?['totalCount']),
      hasNext: info?['hasNextPage'] == true && _str(info?['endCursor']) != null,
      endCursor: _str(info?['endCursor']),
    );
  }
}

/// A title a character appears in: its role and its voices (every language).
@immutable
class KitsuAppearance {
  final KitsuPeopleMedia media;

  /// `MAIN`, `RECURRING`, `BACKGROUND`, `CAMEO`.
  final String role;
  final List<KitsuPeopleRef> voices;

  const KitsuAppearance({required this.media, required this.role, this.voices = const []});

  static KitsuAppearance? parse(Map<String, dynamic> m) {
    final media = KitsuPeopleMedia.fromGraphql(m['media']);
    if (media == null) return null;
    return KitsuAppearance(
      media: media,
      role: _str(m['role']) ?? 'BACKGROUND',
      voices: kitsuJapaneseFirst([
        for (final v in _nodes(m['voices']))
          if (_voiceActor(v) case final KitsuPeopleRef p) p,
      ]),
    );
  }

  static KitsuPeopleRef? _voiceActor(Map<String, dynamic> v) {
    final p = _map(v['person']);
    final id = _str(p?['id']);
    final name = _str(p?['name']);
    if (id == null || name == null) return null;
    return KitsuPeopleRef(id: id, name: name, imageUrl: _imageUrl(p?['image']), locale: _str(v['locale']));
  }
}

/// [people] with the Japanese voices first, the others in their order.
List<KitsuPeopleRef> kitsuJapaneseFirst(List<KitsuPeopleRef> people) => [
      for (final p in people)
        if (p.isJapanese) p,
      for (final p in people)
        if (!p.isJapanese) p,
    ];

@immutable
class KitsuCharacterDetail {
  final String id;
  final String? slug;
  final KitsuPeopleNames names;

  /// Kitsu's description (HTML or text with line breaks).
  final String? description;
  final String? imageUrl;

  const KitsuCharacterDetail({
    required this.id,
    required this.names,
    this.slug,
    this.description,
    this.imageUrl,
  });

  String get name => names.display;
}

/// The first screen of a character page.
@immutable
class KitsuCharacterPage {
  final KitsuCharacterDetail detail;
  final KitsuPeopleChunk<KitsuAppearance> appearances;

  /// The id of the user's favourite of this character; null when it is not one (or signed out).
  final String? favouriteId;

  const KitsuCharacterPage(this.detail, this.appearances, {this.favouriteId});

  KitsuCharacterPage withFavourite(String? id) => KitsuCharacterPage(detail, appearances, favouriteId: id);

  static KitsuCharacterPage? parse(Object? json) {
    final c = _map(json);
    final id = _str(c?['id']);
    if (c == null || id == null) return null;
    final display = _str(_map(c['names'])?['canonical']) ?? '';
    return KitsuCharacterPage(
      KitsuCharacterDetail(
        id: id,
        slug: _str(c['slug']),
        names: KitsuPeopleNames.parse(c['names'], display: display),
        description: _localized(c['description']),
        imageUrl: _str(_map(_map(c['image'])?['original'])?['url']),
      ),
      KitsuPeopleChunk.parse(c['media'], KitsuAppearance.parse),
    );
  }
}

/// One voice of a person: the character, the title, the role of the character in it.
@immutable
class KitsuVoiceNode {
  final KitsuPeopleMedia media;
  final KitsuPeopleRef character;
  final String role;
  final String? locale;

  const KitsuVoiceNode({required this.media, required this.character, required this.role, this.locale});

  static KitsuVoiceNode? parse(Map<String, dynamic> m) {
    final mc = _map(m['mediaCharacter']);
    final media = KitsuPeopleMedia.fromGraphql(mc?['media']);
    final c = _map(mc?['character']);
    final id = _str(c?['id']);
    final name = _str(_map(c?['names'])?['canonical']);
    if (media == null || id == null || name == null) return null;
    return KitsuVoiceNode(
      media: media,
      character: KitsuPeopleRef(id: id, name: name, imageUrl: _imageUrl(c?['image'])),
      role: _str(mc?['role']) ?? 'BACKGROUND',
      locale: _str(m['locale']),
    );
  }
}

/// A title a person voices characters in: one card per title, every character voiced.
@immutable
class KitsuVoiceRole {
  final KitsuPeopleMedia media;

  /// The biggest role of the characters (`MAIN` over the others).
  final String role;
  final List<KitsuPeopleRef> characters;

  /// The dub languages (`ja_jp`, `en`…).
  final Set<String> locales;

  const KitsuVoiceRole({required this.media, required this.role, this.characters = const [], this.locales = const {}});

  static int _rank(String role) => switch (role) { 'MAIN' => 0, 'RECURRING' => 1, 'BACKGROUND' => 2, _ => 3 };

  /// Groups [more] into [existing] by title (a title seen again adds its characters).
  static List<KitsuVoiceRole> merge(List<KitsuVoiceRole> existing, Iterable<KitsuVoiceNode> more) {
    final out = [...existing];
    final at = {for (var i = 0; i < out.length; i++) out[i].media.id: i};
    for (final n in more) {
      final i = at[n.media.id];
      if (i == null) {
        at[n.media.id] = out.length;
        out.add(KitsuVoiceRole(media: n.media, role: n.role, characters: [n.character], locales: {if (n.locale != null) n.locale!}));
        continue;
      }
      final r = out[i];
      final known = r.characters.any((c) => c.id == n.character.id);
      out[i] = KitsuVoiceRole(
        media: r.media,
        role: _rank(n.role) < _rank(r.role) ? n.role : r.role,
        characters: known ? r.characters : [...r.characters, n.character],
        locales: {...r.locales, if (n.locale != null) n.locale!},
      );
    }
    return out;
  }
}

/// A staff credit node of a person.
@immutable
class KitsuStaffNode {
  final KitsuPeopleMedia media;
  final String role;
  const KitsuStaffNode(this.media, this.role);

  static KitsuStaffNode? parse(Map<String, dynamic> m) {
    final media = KitsuPeopleMedia.fromGraphql(m['media']);
    return media == null ? null : KitsuStaffNode(media, _str(m['role']) ?? '');
  }
}

/// A title a person worked on, with each of their roles in it.
@immutable
class KitsuStaffCredit {
  final KitsuPeopleMedia media;
  final List<String> roles;
  const KitsuStaffCredit(this.media, this.roles);

  static List<KitsuStaffCredit> merge(List<KitsuStaffCredit> existing, Iterable<KitsuStaffNode> more) {
    final out = [...existing];
    final at = {for (var i = 0; i < out.length; i++) out[i].media.id: i};
    for (final n in more) {
      final i = at[n.media.id];
      if (i == null) {
        at[n.media.id] = out.length;
        out.add(KitsuStaffCredit(n.media, [if (n.role.isNotEmpty) n.role]));
      } else if (n.role.isNotEmpty && !out[i].roles.contains(n.role)) {
        out[i] = KitsuStaffCredit(out[i].media, [...out[i].roles, n.role]);
      }
    }
    return out;
  }
}

@immutable
class KitsuPersonDetail {
  final String id;
  final String? slug;
  final KitsuPeopleNames names;

  /// `YYYY-MM-DD`, when Kitsu knows it.
  final String? birthday;
  final String? description;
  final String? imageUrl;

  const KitsuPersonDetail({
    required this.id,
    required this.names,
    this.slug,
    this.birthday,
    this.description,
    this.imageUrl,
  });

  String get name => names.display;

  DateTime? get birthDate => birthday == null ? null : DateTime.tryParse(birthday!);
}

/// The first screen of a person page.
@immutable
class KitsuPersonPage {
  final KitsuPersonDetail detail;
  final KitsuPeopleChunk<KitsuVoiceNode> voices;
  final KitsuPeopleChunk<KitsuStaffNode> staff;
  final String? favouriteId;

  const KitsuPersonPage(this.detail, this.voices, this.staff, {this.favouriteId});

  KitsuPersonPage withFavourite(String? id) => KitsuPersonPage(detail, voices, staff, favouriteId: id);

  static KitsuPersonPage? parse(Object? json) {
    final p = _map(json);
    final id = _str(p?['id']);
    if (p == null || id == null) return null;
    final display = _str(p['name']) ?? '';
    return KitsuPersonPage(
      KitsuPersonDetail(
        id: id,
        slug: _str(p['slug']),
        names: KitsuPeopleNames.parse(p['names'], display: display),
        birthday: _str(p['birthday']),
        description: _localized(p['description']),
        imageUrl: _str(_map(_map(p['image'])?['original'])?['url']),
      ),
      KitsuPeopleChunk.parse(p['voices'], KitsuVoiceNode.parse),
      KitsuPeopleChunk.parse(p['mediaStaff'], KitsuStaffNode.parse),
    );
  }
}

/// A title of a company with every role the company had in it.
@immutable
class KitsuCompanyWork {
  final KitsuPeopleMedia media;

  /// `studio`, `producer`, `licensor`, `serialization` (lower case, as JSON:API sends them).
  final List<String> roles;
  const KitsuCompanyWork(this.media, this.roles);
}

/// A company (studio, producer, licensor, magazine) and all its titles. Kitsu has no picture
/// nor description for companies.
@immutable
class KitsuCompanyPage {
  final String id;
  final String? slug;
  final String name;
  final List<KitsuCompanyWork> works;

  const KitsuCompanyPage({required this.id, required this.name, this.slug, this.works = const []});

  /// The roles present, in Kitsu's order.
  List<String> get roles {
    final present = {for (final w in works) ...w.roles};
    return [for (final r in kitsuCompanyRoles) if (present.contains(r)) r];
  }

  static KitsuCompanyPage? parse(Object? json) {
    final m = _map(json);
    if (m == null) return null;
    final doc = KitsuDocument.from(m);
    if (doc.data.isEmpty) return null;
    final producer = doc.data.first;
    final id = _str(producer['id']);
    if (id == null) return null;
    final a = kitsuAttrs(producer);
    final works = <KitsuCompanyWork>[];
    final at = <String, int>{};
    for (final production in doc.relatedAll(producer, 'productions')) {
      final media = KitsuPeopleMedia.fromResource(doc.related(production, 'media'));
      if (media == null) continue;
      final role = _str(kitsuAttrs(production)['role'])?.toLowerCase() ?? '';
      final key = media.category + media.id;
      final i = at[key];
      if (i == null) {
        at[key] = works.length;
        works.add(KitsuCompanyWork(media, [if (role.isNotEmpty) role]));
      } else if (role.isNotEmpty && !works[i].roles.contains(role)) {
        works[i] = KitsuCompanyWork(works[i].media, [...works[i].roles, role]);
      }
    }
    return KitsuCompanyPage(id: id, slug: _str(a['slug']), name: _str(a['name']) ?? '', works: works);
  }
}

/// The company roles of Kitsu, in the order the chips show them.
const List<String> kitsuCompanyRoles = ['studio', 'producer', 'licensor', 'serialization'];

/// The user's favourite characters and people (item id → favourite id).
@immutable
class KitsuPeopleFavourites {
  final Map<String, String> characters;
  final Map<String, String> people;
  const KitsuPeopleFavourites({this.characters = const {}, this.people = const {}});

  static KitsuPeopleFavourites parse(Object? json) {
    final characters = <String, String>{};
    final people = <String, String>{};
    for (final f in _nodes(_map(json)?['favorites'])) {
      final id = _str(f['id']);
      final item = _map(f['item']);
      final itemId = _str(item?['id']);
      if (id == null || itemId == null) continue;
      switch (item?['__typename']) {
        case 'Character':
          characters[itemId] = id;
        case 'Person':
          people[itemId] = id;
      }
    }
    return KitsuPeopleFavourites(characters: characters, people: people);
  }

  Map<String, Object?> toJson() => {
        'favorites': {
          'nodes': [
            for (final e in characters.entries) {'id': e.value, 'item': {'__typename': 'Character', 'id': e.key}},
            for (final e in people.entries) {'id': e.value, 'item': {'__typename': 'Person', 'id': e.key}},
          ],
        },
      };

  KitsuPeopleFavourites withItem(KitsuFavouriteKind kind, String itemId, String? favouriteId) {
    final map = {...(kind == KitsuFavouriteKind.character ? characters : people)};
    if (favouriteId == null) {
      map.remove(itemId);
    } else {
      map[itemId] = favouriteId;
    }
    return kind == KitsuFavouriteKind.character
        ? KitsuPeopleFavourites(characters: map, people: people)
        : KitsuPeopleFavourites(characters: characters, people: map);
  }
}

enum KitsuFavouriteKind {
  character('CHARACTER'),
  person('PERSON');

  const KitsuFavouriteKind(this.graphql);

  /// `FavoriteEnum` value.
  final String graphql;
}

/// Kitsu could not add or remove the favourite (`errors` of the mutation).
class KitsuFavouriteError implements Exception {
  final List<String> kinds;
  const KitsuFavouriteError(this.kinds);

  @override
  String toString() => 'KitsuFavouriteError(${kinds.join(', ')})';
}

// =============================================================================
// Service
// =============================================================================

/// The reads of the Kitsu character, person and company pages, and the favourite toggle.
///
/// - A page's first screen is ONE request: JSON:API for a character (every appearance with every
///   voice: Kitsu's GraphQL has no voices for a character; signed in, the favourites leave at
///   the same time when they are not kept), a GraphQL batch for a person (voices with their
///   characters and titles, staff credits; the user's favourite characters and people in the
///   same request when they are not known yet);
///   the JSON:API producer with every production included for a company (GraphQL has no
///   company titles).
/// - Every answer is kept in memory and on the device for [ttl] (`kitsuCached`), so reopening a
///   page, or restarting within that age, sends nothing; `force` (pull to refresh) reads again.
/// - The next pages of a long list (a cursor) are cached the same way.
class KitsuPeopleService {
  KitsuPeopleService({
    KitsuGraphql? graphql,
    KitsuHttp? http,
    KitsuMemoryCache? cache,
    bool Function()? signedIn,
    String? Function()? owner,
    this.ttl = const Duration(minutes: 30),
  })  : _graphql = graphql,
        _http = http,
        _cache = cache,
        _signedIn = signedIn,
        _owner = owner;

  /// Replaced by tests.
  static KitsuPeopleService instance = KitsuPeopleService();

  final KitsuGraphql? _graphql;
  final KitsuHttp? _http;
  final KitsuMemoryCache? _cache;
  final bool Function()? _signedIn;
  final String? Function()? _owner;
  final Duration ttl;

  KitsuGraphql get _gql => _graphql ?? KitsuGraphql.instance;
  KitsuHttp get _rest => _http ?? KitsuHttp.instance;
  KitsuMemoryCache get cache => _cache ?? KitsuMemoryCache.instance;

  bool get signedIn => _signedIn?.call() ?? UserManager.instance.isAuthenticated(AccountType.kitsu);
  String? get _user => signedIn ? (_owner?.call() ?? UserKitsuV2.instance.username) : null;

  /// Voices and staff credits of a person's first screen, and of each next page.
  static const int rolesPage = 200;

  // Original only: Kitsu's resized views of character and person pictures are broken (see
  // `kitsu_cast_jsonapi.dart`); the originals are small.
  static const String _image = 'original { url }';
  static const String _pageInfo = 'totalCount pageInfo { hasNextPage endCursor }';

  @visibleForTesting
  static const String mediaFields = '__typename id slug titles { canonical } startDate averageRating userCount '
      'posterImage { $_image } ... on Anime { subtype episodeCount } ... on Manga { subtype chapterCount }';

  static String _voices(String after) => 'voices(first: $rolesPage$after) { $_pageInfo nodes { locale mediaCharacter { role '
      'character { id names { canonical } image { $_image } } media { $mediaFields } } } }';

  static String _staff(String after) =>
      'mediaStaff(first: $rolesPage$after) { $_pageInfo nodes { role media { $mediaFields } } }';

  @visibleForTesting
  static final String personFields = 'id slug name names { alternatives original romanized localized } birthday '
      'description(locales: ["en"]) image { original { url } } ${_voices('')} ${_staff('')}';

  static const String _favouritesField = 'currentProfile { favorites(first: 2000) { nodes { id item { __typename '
      '... on Character { id } ... on Person { id } } } } }';

  /// `jsonapi`: the character pages kept before were GraphQL's, with no voices.
  static String characterKey(String id) => 'people:character:jsonapi:v2:$id';
  static String personKey(String id) => 'people:person:v2:$id';
  static String companyKey(String id) => 'people:company:v2:$id';
  static String favouritesKey(String user) => 'people:favs:$user';

  // -- favourites -------------------------------------------------------------

  /// The favourites kept in memory or on the device (no request); null when none is.
  Future<KitsuPeopleFavourites?> _keptFavourites(String key) async {
    final mem = cache.peek<KitsuPeopleFavourites>(key, maxAge: ttl);
    if (mem != null) return mem;
    final disk = await cache.disk.read(key, maxAge: ttl);
    if (disk == null) return null;
    final favs = KitsuPeopleFavourites.parse(disk.json);
    cache.put(key, favs, at: disk.at);
    return favs;
  }

  void _keepFavourites(String key, Object? json) {
    final favs = KitsuPeopleFavourites.parse(json);
    cache.put(key, favs);
    cache.disk.write(key, json, maxAge: ttl).ignore();
  }

  /// The user's favourite characters and people (one request when not kept).
  Future<KitsuPeopleFavourites> favourites({bool force = false}) async {
    final user = _user;
    if (user == null) return const KitsuPeopleFavourites();
    return kitsuCached(
      favouritesKey(user),
      maxAge: ttl,
      force: force,
      cache: cache,
      load: () async => (await _gql.batch({'me': _favouritesField}, auth: true)).data['me'],
      parse: KitsuPeopleFavourites.parse,
    );
  }

  /// Reads one page root ([alias] → [field]) with the favourites in the same request when they
  /// are not kept yet; a session that expired only loses the favourites.
  Future<Object?> _pageRead(
    String alias,
    String field,
    String id, {
    required String? favKey,
    required bool withFavourites,
  }) async {
    final vars = {'id': KitsuGqlVar('ID!', id)};
    if (favKey != null && withFavourites) {
      try {
        final batch = await _gql.batch({alias: field, 'me': _favouritesField}, variables: vars, auth: true);
        if (batch.data['me'] != null) _keepFavourites(favKey, batch.data['me']);
        return batch[alias] ?? (throw batch.errors[alias] ?? const KitsuHttpError(404));
      } on KitsuSessionExpired {
        // Read the page without the account.
      }
    }
    final batch = await _gql.batch({alias: field}, variables: vars);
    return batch[alias] ?? (throw batch.errors[alias] ?? const KitsuHttpError(404));
  }

  Future<String?> _favouriteOf(String? favKey, KitsuFavouriteKind kind, String id, {bool force = false}) async {
    if (favKey == null) return null;
    final KitsuPeopleFavourites favs;
    try {
      favs = (force ? null : await _keptFavourites(favKey)) ?? await favourites(force: force);
    } catch (_) {
      // A character's favourites are read apart from its page: a session that expired only
      // loses the heart.
      if (kind != KitsuFavouriteKind.character) rethrow;
      return null;
    }
    return (kind == KitsuFavouriteKind.character ? favs.characters : favs.people)[id];
  }

  // -- pages ------------------------------------------------------------------

  /// The character [id] with every appearance, each with every voice: ONE JSON:API request
  /// (`/characters/{id}?include=mediaCharacters.media,mediaCharacters.voices.person`; Kitsu's
  /// GraphQL has no voices for a character). Signed in, the user's favourites are read at the
  /// same time when they are not kept. Throws [KitsuHttpError] 404 when Kitsu has no such
  /// character.
  Future<KitsuCharacterPage> characterPage(String id, {bool force = false}) async {
    final user = _user;
    final favKey = user == null ? null : favouritesKey(user);
    // Started with the page, not after it: both requests leave together.
    final favourite = _favouriteOf(favKey, KitsuFavouriteKind.character, id, force: force);
    final page = await kitsuCached<KitsuCharacterPage?>(
      characterKey(id),
      maxAge: ttl,
      force: force,
      cache: cache,
      large: true,
      load: () async => kitsuCharacterFromJsonApi(await _rest.getJson('/characters/$id', query: kitsuCharacterQuery)),
      parse: KitsuCharacterPage.parse,
    );
    if (page == null) throw const KitsuHttpError(404);
    return page.withFavourite(await favourite);
  }

  /// The appearances of the character [id] after [cursor] (an offset, see [kitsuOffsetOf]), each
  /// with every voice (JSON:API). [characterPage] already holds every appearance: this is only
  /// asked when an answer says there are more.
  Future<KitsuPeopleChunk<KitsuAppearance>> characterMedia(String id, String cursor) {
    final offset = kitsuOffsetOf(cursor);
    return kitsuCached(
      '${characterKey(id)}:media:$offset',
      maxAge: ttl,
      cache: cache,
      large: true,
      load: () async => kitsuAppearancesFromJsonApi(
          await _rest.getJson('/media-characters', query: kitsuAppearancesQuery(id, offset: offset)),
          offset: offset),
      parse: (json) => KitsuPeopleChunk.parse(json, KitsuAppearance.parse),
    );
  }

  /// The person [id] with their first voices and staff credits.
  Future<KitsuPersonPage> personPage(String id, {bool force = false}) async {
    final user = _user;
    final favKey = user == null ? null : favouritesKey(user);
    final favsKept = favKey == null || force ? null : await _keptFavourites(favKey);
    final page = await kitsuCached<KitsuPersonPage?>(
      personKey(id),
      maxAge: ttl,
      force: force,
      cache: cache,
      large: true,
      load: () => _pageRead('person', 'findPersonById(id: \$id) { $personFields }', id,
          favKey: favKey, withFavourites: favsKept == null),
      parse: KitsuPersonPage.parse,
    );
    if (page == null) throw const KitsuHttpError(404);
    return page.withFavourite(await _favouriteOf(favKey, KitsuFavouriteKind.person, id));
  }

  /// The next voices of the person [id] after [cursor].
  Future<KitsuPeopleChunk<KitsuVoiceNode>> personVoices(String id, String cursor) => kitsuCached(
        '${personKey(id)}:voices:$cursor',
        maxAge: ttl,
        cache: cache,
        large: true,
        load: () async => (await _gql.batch(
          {'person': 'findPersonById(id: \$id) { ${_voices(', after: \$after')} }'},
          variables: {'id': KitsuGqlVar('ID!', id), 'after': KitsuGqlVar('String', cursor)},
        ))
            .require('person')['voices'],
        parse: (json) => KitsuPeopleChunk.parse(json, KitsuVoiceNode.parse),
      );

  /// The next staff credits of the person [id] after [cursor].
  Future<KitsuPeopleChunk<KitsuStaffNode>> personStaff(String id, String cursor) => kitsuCached(
        '${personKey(id)}:staff:$cursor',
        maxAge: ttl,
        cache: cache,
        large: true,
        load: () async => (await _gql.batch(
          {'person': 'findPersonById(id: \$id) { ${_staff(', after: \$after')} }'},
          variables: {'id': KitsuGqlVar('ID!', id), 'after': KitsuGqlVar('String', cursor)},
        ))
            .require('person')['mediaStaff'],
        parse: (json) => KitsuPeopleChunk.parse(json, KitsuStaffNode.parse),
      );

  /// The JSON:API query of [companyPage]: the producer and every production with its title.
  @visibleForTesting
  static const Map<String, String> companyQuery = {
    'include': 'productions.media',
    'fields[producers]': 'name,slug,productions',
    'fields[mediaProductions]': 'role,media',
    'fields[anime]': 'canonicalTitle,slug,posterImage,subtype,startDate,averageRating,userCount,episodeCount',
    'fields[manga]': 'canonicalTitle,slug,posterImage,subtype,startDate,averageRating,userCount,chapterCount',
  };

  /// The company [id] with every title and its roles, in one request.
  Future<KitsuCompanyPage> companyPage(String id, {bool force = false}) async {
    final page = await kitsuCached<KitsuCompanyPage?>(
      companyKey(id),
      maxAge: ttl,
      force: force,
      cache: cache,
      large: true,
      load: () => _rest.getJson('/producers/$id', query: companyQuery),
      parse: KitsuCompanyPage.parse,
    );
    if (page == null) throw const KitsuHttpError(404);
    return page;
  }

  // -- writes -----------------------------------------------------------------

  /// Adds the item to the user's favourites ([favouriteId] null) or removes that favourite;
  /// returns the new favourite id (null after a removal). Throws [KitsuSessionExpired] signed
  /// out, [KitsuFavouriteError] when Kitsu refuses.
  Future<String?> toggleFavourite(KitsuFavouriteKind kind, String itemId, String? favouriteId) async {
    final user = _user;
    if (user == null) throw const KitsuSessionExpired();
    final String? result;
    if (favouriteId == null) {
      final r = await _gql.execute(
        r'mutation ($id: ID!, $type: FavoriteEnum!) { favorite { create(input: { id: $id, type: $type }) '
        '{ result { id } errors { __typename } } } }',
        variables: {'id': itemId, 'type': kind.graphql},
        auth: true,
      );
      final payload = _map(_map(r.data['favorite'])?['create']);
      result = _str(_map(payload?['result'])?['id']);
      if (result == null) throw KitsuFavouriteError(_errorKinds(payload));
    } else {
      final r = await _gql.execute(
        r'mutation ($id: ID!) { favorite { delete(input: { favoriteId: $id }) { result { id } errors { __typename } } } }',
        variables: {'id': favouriteId},
        auth: true,
      );
      final payload = _map(_map(r.data['favorite'])?['delete']);
      final errors = _errorKinds(payload);
      if (errors.isNotEmpty) throw KitsuFavouriteError(errors);
      result = null;
    }
    final key = favouritesKey(user);
    final favs = await _keptFavourites(key) ?? const KitsuPeopleFavourites();
    final next = favs.withItem(kind, itemId, result);
    cache.put(key, next);
    cache.disk.write(key, next.toJson(), maxAge: ttl).ignore();
    return result;
  }

  static List<String> _errorKinds(Map<String, dynamic>? payload) {
    final errors = payload?['errors'];
    return errors is List ? [for (final e in errors) _str(_map(e)?['__typename']) ?? 'Error'] : const [];
  }
}
