import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/cache/bookmarks.dart';
import 'package:mywatchlist/cache/top_characters.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/contentdetailedscreen.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/section_states.dart';
import 'package:mywatchlist/screens/MAL/voice_collage_screen.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/character_page.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/MAL/home/animecharacterwidget.dart'
    show emptyAvatarIconColor, formatPersonName;
import 'package:mywatchlist/widgets/bookmarks/bookmark_button.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/app_popup_menu.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/avatar_widget.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/common/share_builder.dart';
import 'package:mywatchlist/widgets/common/smooth_collapse.dart';
import 'package:mywatchlist/widgets/common/social_links.dart';
import 'package:mywatchlist/widgets/common/translator.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';
import 'package:shared_preferences/shared_preferences.dart';

// =============================================================================
// Data (plain objects built in a background isolate)
// =============================================================================

enum _SectionId {
  animeography,
  mangaography,
  voiceActors,
  voiceRoles,
  animeStaff,
  publishedManga,
}

enum _VoiceSort { recent, favorites, title }

class _VoiceAnimeSeries {
  final int? animeId;
  final String title;
  final String? image;
  final String? role;

  const _VoiceAnimeSeries({
    this.animeId,
    required this.title,
    this.image,
    this.role,
  });
}

class _Entry {
  final int id;
  final String title;
  final String? image;
  final String? subtitle;

  /// The anime of a voice role (its title), when the source gives it.
  final String? anime;

  /// All anime series in which this character is voiced by the person.
  final List<_VoiceAnimeSeries> series;

  const _Entry(
    this.id,
    this.title,
    this.image,
    this.subtitle, [
    this.anime,
    this.series = const [],
  ]);
}

class _Section {
  final _SectionId id;
  final String category;
  final List<_Entry> entries;

  const _Section(this.id, this.category, this.entries);
}

class _Profile {
  final String name;
  final String alternateName;
  final String about;
  final String? websiteUrl;
  final int? favorites;
  final String? image;
  final List<_Section> sections;

  /// A person's birthday (Jikan's `birthday`), when known.
  final DateTime? birthday;

  /// Favorites of the voiced characters when the source gives them (MAL's
  /// person page does, Jikan does not).
  final Map<int, int> roleFavorites;

  const _Profile({
    required this.name,
    required this.alternateName,
    required this.about,
    this.websiteUrl,
    required this.favorites,
    required this.image,
    required this.sections,
    this.roleFavorites = const {},
    this.birthday,
  });

  _Section? section(_SectionId id) {
    for (final s in sections) {
      if (s.id == id) return s;
    }
    return null;
  }
}

Map<String, dynamic>? _map(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : null;

String? _jpg(Object? images, {String? fallbackImageUrl}) {
  final sizes = jikanImageSizes(images, fallbackImageUrl: fallbackImageUrl);
  final url = sizes.large ?? sizes.medium ?? sizes.small;
  return url != null && !RoundAvatar.isPlaceholderUrl(url) ? url : null;
}

/// Entries of a Jikan (`jikan-edge` or Jikan v4 / Tenrai / MalCharacterPage) relation list,
/// one per MAL id (first one wins).
List<_Entry> _entries(
  Object? list, {
  required String key,
  required String titleKey,
  required String subtitleKey,
  String? animeKey,
  String? flatIdKey,
  String? flatTitleKey,
  String? flatImageKey,
  String? flatSubtitleKey,
  String? flatAnimeKey,
}) {
  if (list is! List) return const [];
  final seen = <int>{};
  final out = <_Entry>[];
  for (final raw in list) {
    final row = _map(raw);
    if (row == null) continue;
    final nested = _map(row[key]);
    final int? id;
    final Object? title;
    final String? image;
    Object? subtitle;
    Object? anime;
    if (nested != null) {
      id = jikanInt(nested['malId'] ?? nested['mal_id']);
      title = nested[titleKey];
      image = _jpg(nested['images'], fallbackImageUrl: jikanStr(nested['imageUrl'] ?? nested['image_url']));
      subtitle = row[subtitleKey];
      anime = animeKey == null ? null : _map(row[animeKey])?['title'];
    } else {
      id = jikanInt(
        (flatIdKey != null ? row[flatIdKey] : null) ?? row['malId'] ?? row['mal_id'],
      );
      title = (flatTitleKey != null ? row[flatTitleKey] : null) ?? row[titleKey];
      image = _jpg(
        row['images'],
        fallbackImageUrl: jikanStr(
          (flatImageKey != null ? row[flatImageKey] : null) ??
              row['imageUrl'] ??
              row['image_url'],
        ),
      );
      subtitle = (flatSubtitleKey != null ? row[flatSubtitleKey] : null) ?? row[subtitleKey];
      if (subtitle is List) {
        subtitle = subtitle.map((e) => '$e').where((e) => e.isNotEmpty).join(', ');
      }
      final animeMap = animeKey != null ? _map(row[animeKey]) : null;
      anime = (flatAnimeKey != null ? row[flatAnimeKey] : null) ??
          animeMap?['title'];
    }
    if (id == null || !seen.add(id)) continue;
    final rawTitle = title is String && title.isNotEmpty ? title : '?';
    out.add(_Entry(
      id,
      key == 'person' || key == 'character' ? formatPersonName(rawTitle) : rawTitle,
      image,
      subtitle is String && subtitle.isNotEmpty ? subtitle : null,
      anime is String && anime.isNotEmpty ? anime : null,
    ));
  }
  return out;
}

/// Groups a person's voice acting roles by character ID while preserving every
/// anime series for each character (ordered by first appearance).
List<_Entry> _voiceRoleEntries(Object? list) {
  if (list is! List) return const [];
  final order = <int>[];
  final byId = <int, _VoiceRoleAccum>{};

  for (final raw in list) {
    final row = _map(raw);
    if (row == null) continue;
    final nestedChar = _map(row['character']);
    final nestedAnime = _map(row['anime']);

    final int? charId;
    final String charName;
    final String? charImage;
    final String? role;

    if (nestedChar != null) {
      charId = jikanInt(nestedChar['malId'] ?? nestedChar['mal_id']);
      final rawName = nestedChar['name'];
      charName = rawName is String && rawName.isNotEmpty ? formatPersonName(rawName) : '?';
      charImage = _jpg(
        nestedChar['images'],
        fallbackImageUrl:
            jikanStr(nestedChar['imageUrl'] ?? nestedChar['image_url']),
      );
      role = jikanStr(row['role']);
    } else {
      charId = jikanInt(row['characterId'] ?? row['malId'] ?? row['mal_id']);
      final rawName = row['characterName'] ?? row['name'];
      charName = rawName is String && rawName.isNotEmpty ? formatPersonName(rawName) : '?';
      charImage = _jpg(
        row['images'],
        fallbackImageUrl: jikanStr(
          row['characterImageUrl'] ?? row['imageUrl'] ?? row['image_url'],
        ),
      );
      final rawRole = row['characterRole'] ?? row['role'];
      role = rawRole is List
          ? rawRole.map((e) => '$e').where((e) => e.isNotEmpty).join(', ')
          : jikanStr(rawRole);
    }

    if (charId == null) continue;

    final int? animeId = jikanInt(
      nestedAnime?['malId'] ?? nestedAnime?['mal_id'] ?? row['animeId'],
    );
    final String? animeTitle = jikanStr(
      nestedAnime?['title'] ?? row['animeTitle'],
    );
    final String? animeImage = _jpg(
      nestedAnime?['images'],
      fallbackImageUrl: jikanStr(
        nestedAnime?['imageUrl'] ??
            nestedAnime?['image_url'] ??
            row['animeImageUrl'],
      ),
    );

    final acc = byId.putIfAbsent(charId, () {
      order.add(charId!);
      return _VoiceRoleAccum(
        id: charId,
        name: charName,
        image: charImage,
        role: role,
      );
    });
    if (acc.image == null && charImage != null) acc.image = charImage;
    if (role != null && role.toLowerCase() == 'main') {
      acc.role = role;
    } else if (acc.role == null && role != null) {
      acc.role = role;
    }
    if (animeTitle != null && animeTitle.isNotEmpty) {
      final key = animeId != null ? 'id:$animeId' : 't:$animeTitle';
      if (acc.seenSeries.add(key)) {
        acc.series.add(_VoiceAnimeSeries(
          animeId: animeId,
          title: animeTitle,
          image: animeImage,
          role: role,
        ));
      }
    }
  }

  return [
    for (final id in order)
      () {
        final a = byId[id]!;
        return _Entry(
          a.id,
          a.name,
          a.image,
          a.role,
          a.series.isNotEmpty ? a.series.first.title : null,
          List.unmodifiable(a.series),
        );
      }(),
  ];
}

class _VoiceRoleAccum {
  final int id;
  final String name;
  String? image;
  String? role;
  final Set<String> seenSeries = {};
  final List<_VoiceAnimeSeries> series = [];

  _VoiceRoleAccum({
    required this.id,
    required this.name,
    this.image,
    this.role,
  });
}

/// Parses a Jikan `characters/{id}/full` or `people/{id}/full` body. Runs in
/// a background isolate: the answer can be hundreds of kilobytes.
_Profile _parseProfile((String, bool) args) {
  final (body, isCharacter) = args;
  return _profileFromData(
      _map(_map(jsonDecode(body))?['data']) ?? const {}, isCharacter);
}

/// Builds the profile from Jikan's `data` object, or from MyAnimeList's page
/// parsed into the same shape ([MalCharacterPage]).
_Profile _profileFromData(Map<String, dynamic> data, bool isCharacter) {
  final name = formatPersonName((data['name'] as String?) ?? '');
  String alternate;
  if (isCharacter) {
    alternate = ((data['nameKanji'] ?? data['name_kanji']) as String?) ?? '';
  } else {
    final given = ((data['givenName'] ?? data['given_name']) as String?) ?? '';
    final family = ((data['familyName'] ?? data['family_name']) as String?) ?? '';
    alternate = [family, given].where((e) => e.isNotEmpty).join(' ');
  }
  final sections = isCharacter
      ? [
          _Section(
            _SectionId.animeography,
            'anime',
            _entries(data['anime'],
                key: 'anime', titleKey: 'title', subtitleKey: 'role'),
          ),
          _Section(
            _SectionId.mangaography,
            'manga',
            _entries(data['manga'],
                key: 'manga', titleKey: 'title', subtitleKey: 'role'),
          ),
          _Section(
            _SectionId.voiceActors,
            'person',
            _entries(data['voices'],
                key: 'person', titleKey: 'name', subtitleKey: 'language'),
          ),
        ]
      : [
          _Section(
            _SectionId.voiceRoles,
            'character',
            _voiceRoleEntries(data['voices']),
          ),
          _Section(
            _SectionId.animeStaff,
            'anime',
            _entries(
              data['anime'],
              key: 'anime',
              titleKey: 'title',
              subtitleKey: 'position',
              flatIdKey: 'animeId',
              flatTitleKey: 'animeTitle',
              flatSubtitleKey: 'positions',
            ),
          ),
          _Section(
            _SectionId.publishedManga,
            'manga',
            _entries(
              data['manga'],
              key: 'manga',
              titleKey: 'title',
              subtitleKey: 'position',
              flatIdKey: 'mangaId',
              flatTitleKey: 'mangaTitle',
              flatSubtitleKey: 'positions',
            ),
          ),
        ];
  final roleFavorites = <int, int>{};
  if (!isCharacter && data['voices'] is List) {
    for (final raw in data['voices'] as List) {
      final row = _map(raw);
      final id = jikanInt(
        _map(row?['character'])?['malId'] ??
            _map(row?['character'])?['mal_id'] ??
            row?['characterId'],
      );
      final fav = jikanInt(row?['favorites']);
      if (id != null && fav != null) roleFavorites.putIfAbsent(id, () => fav);
    }
  }
  final rawWebsite = jikanStr(data['website_url'] ?? data['websiteUrl'] ?? data['website']);
  final websiteUrl = (rawWebsite != null &&
          (rawWebsite.startsWith('http://') || rawWebsite.startsWith('https://')) &&
          rawWebsite != 'http://' &&
          rawWebsite != 'https://')
      ? rawWebsite
      : null;
  return _Profile(
    name: name,
    alternateName: alternate,
    about: ((data['about'] as String?) ?? '')
        .replaceFirst(RegExp(r'\s*<div\s*$'), '')
        .trim(),
    websiteUrl: websiteUrl,
    favorites: jikanInt(data['favorites']),
    image: _jpg(data['images'], fallbackImageUrl: jikanStr(data['imageUrl'] ?? data['image_url'])),
    sections: sections,
    roleFavorites: roleFavorites,
    birthday: data['birthday'] is String ? DateTime.tryParse(data['birthday'] as String) : null,
  );
}

List<String> _parsePictures(String body) {
  final data = _map(jsonDecode(body))?['data'];
  if (data is! List) return const [];
  return [
    for (final e in data)
      if (_jpg(e, fallbackImageUrl: jikanStr(_map(e)?['imageUrl'] ?? _map(e)?['image_url']))
          case final String url)
        url,
  ];
}

/// Favorites of characters already looked up, kept for the session so a
/// second sort (or another person's page) does not ask Jikan again.
final Map<int, int> _favoritesCache = {};

// =============================================================================
// Screen
// =============================================================================

/// A screen that displays details for a MAL character or person (seiyuu/staff).
///
/// Pass [category] = `'character'` (default) for characters, or `'person'`
/// for voice actors / staff members. The page is a MyAnimeList screen whatever
/// tracker is active: it prefers MyAnimeList's own page ([MalCharacterPage])
/// so character spoilers and person external links stay intact, falling back
/// to Jikan by MAL id.
class CharacterScreen extends StatefulWidget {
  final int id;
  final String category;

  const CharacterScreen({
    super.key,
    required this.id,
    this.category = 'character',
  });

  @override
  State<CharacterScreen> createState() => _CharacterScreenState();
}

class _CharacterScreenState extends State<CharacterScreen> {
  _Profile? _profile;
  bool _failed = false;

  /// About (0) or Details (1): the quick look and the full lists, one at a time.
  int _tab = 0;

  /// Voice acting roles as a grid of pictures (true) or as the detailed list.
  bool _voiceGrid = _savedVoiceGrid;
  static bool _savedVoiceGrid = false;
  static const String _voiceGridKey = 'character_voice_roles_grid';

  Future<void> _loadVoiceView() async {
    final prefs = await SharedPreferences.getInstance();
    final grid = prefs.getBool(_voiceGridKey) ?? false;
    _savedVoiceGrid = grid;
    if (mounted && grid != _voiceGrid) setState(() => _voiceGrid = grid);
  }

  Future<void> _setVoiceGrid(bool grid) async {
    setState(() => _voiceGrid = grid);
    _savedVoiceGrid = grid;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_voiceGridKey, grid);
  }

  Widget _voiceViewButton() => IconButton(
        tooltip: _voiceGrid ? S.current.Prefs_Display_List : S.current.Prefs_Display_Grid,
        icon: Icon(_voiceGrid ? Icons.view_agenda_outlined : Icons.grid_view_rounded),
        onPressed: () => _setVoiceGrid(!_voiceGrid),
      );
  _VoiceSort _sort = _VoiceSort.recent;
  List<_Entry> _voices = const [];
  final ValueNotifier<List<String>> _pictures = ValueNotifier(const []);
  final ValueNotifier<(int, int)?> _sortProgress = ValueNotifier(null);
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<bool> _showBarTitle = ValueNotifier(false);
  final GlobalKey _headerNameKey = GlobalKey();

  /// Incremented to cancel a running favorites lookup.
  int _run = 0;

  bool get _isCharacter => widget.category == 'character';
  String get _path => _isCharacter ? 'characters' : 'people';
  String get _url => 'https://myanimelist.net/'
      '${_isCharacter ? 'character' : 'people'}/${widget.id}';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
    unawaited(_loadVoiceView());
  }

  @override
  void dispose() {
    _run++;
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _showBarTitle.dispose();
    _pictures.dispose();
    _sortProgress.dispose();
    super.dispose();
  }

  void _onScroll() {
    final ctx = _headerNameKey.currentContext;
    if (ctx == null) {
      if (_showBarTitle.value) _showBarTitle.value = false;
      return;
    }
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final bottomY = box.localToGlobal(Offset(0, box.size.height)).dy;
    final barBottom = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final shouldShow = bottomY <= barBottom;
    if (_showBarTitle.value != shouldShow) {
      _showBarTitle.value = shouldShow;
    }
  }

  // ---------------------------------------------------------------------------
  // Data
  // ---------------------------------------------------------------------------

  Future<void> _load() async {
    if (_failed || _profile != null) {
      setState(() {
        _failed = false;
        _profile = null;
      });
    }
    try {
      // Prefer MAL's own page so character spoiler wrappers AND person
      // external `<a href>` / `Website:` links remain intact, falling back to Jikan/Tenrai.
      _Profile? malProfile;
      try {
        malProfile = await _fromMal();
      } catch (_) {}
      final profile = malProfile ?? await _fromJikan();
      _favoritesCache.addAll(profile.roleFavorites);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _voices = List.of(profile.section(_SectionId.voiceRoles)?.entries ??
            const <_Entry>[]);
      });
      unawaited(_loadPictures(profile.image));
    } catch (e) {
      debugPrint('Character page failed: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<_Profile> _fromJikan() async {
    final res = await JikanClient.instance
        .get(Uri.parse('${Constants.jikanV4}/$_path/${widget.id}/full'));
    if (res.statusCode != 200) throw StateError('HTTP ${res.statusCode}');
    return compute(_parseProfile, (res.body, _isCharacter));
  }

  Future<_Profile> _fromMal() async {
    final data =
        await MalCharacterPage.load(widget.id, isCharacter: _isCharacter);
    return _profileFromData(data, _isCharacter);
  }

  /// Extra pictures are a bonus: a failure leaves the main picture alone.
  Future<void> _loadPictures(String? main) async {
    if (main != null) _pictures.value = [main];
    try {
      final res = await JikanClient.instance
          .get(Uri.parse('${Constants.jikanV4}/$_path/${widget.id}/pictures'));
      if (res.statusCode != 200 || !mounted) return;
      final extra = await compute(_parsePictures, res.body);
      if (!mounted) return;
      final all = <String>[
        if (main != null) main,
        ...extra.where((u) => u != main),
      ];
      if (all.isNotEmpty) _pictures.value = all;
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Voice roles sorting
  // ---------------------------------------------------------------------------

  void _applySort() {
    final base = List.of(
        _profile?.section(_SectionId.voiceRoles)?.entries ?? const <_Entry>[]);
    switch (_sort) {
      case _VoiceSort.recent:
        break;
      case _VoiceSort.title:
        base.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case _VoiceSort.favorites:
        // List.sort is not stable: the original position breaks ties.
        final position = {for (var i = 0; i < base.length; i++) base[i].id: i};
        base.sort((a, b) {
          final byFav =
              (_favoritesCache[b.id] ?? 0).compareTo(_favoritesCache[a.id] ?? 0);
          return byFav != 0 ? byFav : position[a.id]!.compareTo(position[b.id]!);
        });
    }
    setState(() => _voices = base);
  }

  Future<void> _setSort(_VoiceSort sort) async {
    if (sort == _sort) return;
    _run++;
    _sortProgress.value = null;
    _sort = sort;
    _applySort();
    if (sort == _VoiceSort.favorites) await _loadFavorites();
  }

  /// Looks up the favorites of every voiced character not yet known, one at a
  /// time (Jikan allows about 3 requests per second; the client spaces them),
  /// then sorts. A rate limit stops the lookup and sorts with what is known.
  Future<void> _loadFavorites() async {
    final token = ++_run;
    // The shared top-characters list answers most popular roles at once.
    try {
      await TopCharacters.instance.ensureLoaded();
      for (final e in _voices) {
        final fav = TopCharacters.instance.favoritesOf(e.id);
        if (fav != null) _favoritesCache[e.id] = fav;
      }
    } catch (_) {}
    if (!mounted || token != _run) return;
    final missing = [
      for (final e in _voices)
        if (!_favoritesCache.containsKey(e.id)) e.id,
    ];
    if (missing.isEmpty) {
      _applySort();
      return;
    }
    var done = 0;
    _sortProgress.value = (0, missing.length);
    var complete = true;
    String? problem;
    for (final id in missing) {
      if (!mounted || token != _run) return;
      try {
        final res = await JikanClient.instance
            .get(Uri.parse('${Constants.jikanV4}/characters/$id'));
        if (res.statusCode == 429) {
          complete = false;
          problem = S.current.Fch_Rate_Limit;
          break;
        }
        if (res.statusCode == 200) {
          final fav = _map(_map(jsonDecode(res.body))?['data'])?['favorites'];
          _favoritesCache[id] = fav is int ? fav : 0;
        } else if (res.statusCode == 404) {
          _favoritesCache[id] = 0;
        } else {
          complete = false;
        }
      } on JikanUnavailable {
        complete = false;
        problem = S.current.Fch_Sort_Failed;
        break;
      } catch (_) {
        complete = false;
      }
      done++;
      if (mounted && token == _run) _sortProgress.value = (done, missing.length);
    }
    if (!mounted || token != _run) return;
    _sortProgress.value = null;
    _applySort();
    if (problem != null) {
      unawaited(showToast(problem));
    } else if (complete) {
      unawaited(showToast(S.current.Fch_Sorting_Done));
    } else {
      unawaited(showToast(S.current.Fch_Sort_Failed));
    }
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _share(_Profile profile) {
    showShareBuilder(
      context,
      subject: profile.name,
      title: _isCharacter
          ? S.current.Fch_Share_Character
          : S.current.Fch_Share_Person,
      fields: personShareFields(
        url: _url,
        name: profile.name,
        favorites: profile.favorites,
        about: profile.about,
      ),
    );
  }

  /// The voice actor and the characters they voiced as one collage (the roles in the order
  /// the page sorts them), to look at, save or share.
  void _openCollage(_Profile profile) {
    AppRoutes.push<void>(
      context,
      VoiceCollageScreen(
        personId: widget.id,
        name: profile.name,
        image: profile.image,
        birthday: profile.birthday,
        roles: [
          for (final e in _voices)
            VoiceRole(characterId: e.id, name: e.title, image: e.image, anime: e.anime, role: e.subtitle),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final title = profile?.name.isNotEmpty == true
        ? profile!.name
        : (_isCharacter ? S.current.Fch_Character : S.current.Fch_Person);
    return Scaffold(
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverAppBar(
            pinned: true,
            title: ValueListenableBuilder<bool>(
              valueListenable: _showBarTitle,
              builder: (context, show, child) => AnimatedOpacity(
                opacity: (profile != null && show) ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: child,
              ),
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            actions: [
              if (profile != null && profile.name.isNotEmpty)
                BookmarkButton(
                  tracker: AccountType.myanimelist.name,
                  kind: _isCharacter ? BookmarkKind.character : BookmarkKind.person,
                  id: widget.id,
                  title: profile.name,
                  imageUrl: profile.image,
                  subtitle: profile.alternateName.isEmpty
                      ? null
                      : profile.alternateName,
                  malId: widget.id,
                ),
              if (profile != null && !_isCharacter && _voices.isNotEmpty)
                IconButton(
                  tooltip: S.current.Vc_Open,
                  icon: const Icon(Icons.auto_awesome_mosaic_rounded),
                  onPressed: () => _openCollage(profile),
                ),
              if (profile != null)
                AppBarMenu(
                  onShare: () => _share(profile),
                  onOpenInBrowser: () => openInBrowser(context, _url),
                ),
            ],
          ),
          ..._bodySlivers(profile),
          const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
        ],
      ),
    );
  }

  List<Widget> _bodySlivers(_Profile? profile) {
    if (_failed) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: SectionMessage.error(
            message: S.current.Fch_Load_Failed,
            height: 240,
            onRetry: _load,
          ),
        ),
      ];
    }
    if (profile == null) return [const SliverToBoxAdapter(child: _Skeleton())];
    if (!_isCharacter) {
      return _personSlivers(profile);
    }
    return [
      SliverToBoxAdapter(
        child: _Header(
          profile: profile,
          pictures: _pictures,
          nameKey: _headerNameKey,
          heroPrefix: 'char-${widget.id}',
        ),
      ),
      _tabSwitch(),
      if (_tab == 0) ..._aboutSlivers(profile) else ..._detailSlivers(profile),
    ];
  }

  /// DailyAL's About / Details switch under the header.
  Widget _tabSwitch() => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: 0, label: Text(S.current.Fch_About)),
              ButtonSegment(value: 1, label: Text(S.current.Fch_Details)),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),
      );

  List<Widget> _personSlivers(_Profile profile) {
    final website = profile.websiteUrl;
    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: _Header(
          profile: profile,
          pictures: _pictures,
          nameKey: _headerNameKey,
          heroPrefix: 'person-${widget.id}',
        ),
      ),
      // The website and every link of the biography, as icon buttons.
      if (findSocialLinks(profile.about, extra: [if (website != null) website]) case final links when links.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverToBoxAdapter(child: SocialLinksRow(links: links)),
        ),
      if (profile.about.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          sliver: SliverToBoxAdapter(
            child: _PersonBiography(about: profile.about),
          ),
        ),
    ];

    final aboutEnd = slivers.length;
    final otherSections = <_Section>[];
    for (final section in profile.sections) {
      if (section.id == _SectionId.voiceRoles) {
        final entries = _voices;
        if (entries.isEmpty) continue;
        slivers.add(SliverToBoxAdapter(
          child: _SectionHeader(
            title: _sectionTitle(section.id),
            count: entries.length,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [_voiceViewButton(), _sortButton()],
            ),
            progress: _sortProgress,
          ),
        ));
        if (_voiceGrid) {
          // Possibly hundreds of roles: a lazy grid of pictures, as before.
          slivers.add(SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 120,
                mainAxisExtent: 148,
              ),
              itemCount: entries.length,
              itemBuilder: (_, i) => _EntryCard(
                key: ValueKey('voice-grid-${entries[i].id}'),
                entry: entries[i],
                category: section.category,
                favorites: _sort == _VoiceSort.favorites ? _favoritesCache[entries[i].id] : null,
              ),
            ),
          ));
          continue;
        }
        slivers.add(SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          sliver: SliverList.separated(
            itemCount: entries.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) => _VoiceRoleCard(
              key: ValueKey('voice-role-${entries[i].id}'),
              entry: entries[i],
              favorites: _sort == _VoiceSort.favorites
                  ? _favoritesCache[entries[i].id]
                  : null,
            ),
          ),
        ));
      } else if (section.entries.isNotEmpty) {
        otherSections.add(section);
      }
    }

    for (final section in otherSections) {
      slivers.add(SliverToBoxAdapter(
        child: _SectionHeader(
          title: _sectionTitle(section.id),
          count: section.entries.length,
        ),
      ));
      slivers.add(SliverToBoxAdapter(
        child: SizedBox(
          height: 218,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemExtent: 112,
            itemCount: section.entries.length,
            itemBuilder: (_, i) => _EntryCard(
              key: ValueKey(section.entries[i].id),
              entry: section.entries[i],
              category: section.category,
            ),
          ),
        ),
      ));
    }
    // Header, the About / Details switch, then one of the two parts.
    return [
      slivers.first,
      _tabSwitch(),
      if (_tab == 0) ...slivers.sublist(1, aboutEnd) else ...slivers.sublist(aboutEnd),
    ];
  }

  List<Widget> _aboutSlivers(_Profile profile) {
    final style = Theme.of(context).textTheme.bodyLarge;
    final website = profile.websiteUrl;
    final encodedForTranslation = profile.about
        .replaceAll(RegExp(r'\[Spoiler\]', caseSensitive: false), '<<<S>>>')
        .replaceAll(RegExp(r'\[/Spoiler\]', caseSensitive: false), '<<<E>>>');
    return [
      // The website and every link of the biography, as icon buttons.
      if (findSocialLinks(profile.about, extra: [if (website != null) website]) case final links when links.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          sliver: SliverToBoxAdapter(child: SocialLinksRow(links: links)),
        ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        sliver: SliverToBoxAdapter(
          child: profile.about.isEmpty
              ? Text(
                  S.current.Fch_No_About,
                  style: style?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      S.current.Fch_Biography,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 10),
                    TranslatorWidget(
                      content: encodedForTranslation,
                      reversed: true,
                      builder: (context, text) =>
                          _AboutContent(text: text, style: style),
                    ),
                  ],
                ),
        ),
      ),
    ];
  }

  List<Widget> _detailSlivers(_Profile profile) {
    final slivers = <Widget>[];
    for (final section in profile.sections) {
      final isVoices = section.id == _SectionId.voiceRoles;
      final entries = isVoices ? _voices : section.entries;
      if (entries.isEmpty) continue;
      slivers.add(SliverToBoxAdapter(
        child: _SectionHeader(
          title: _sectionTitle(section.id),
          count: entries.length,
          trailing: isVoices ? _sortButton() : null,
          progress: isVoices ? _sortProgress : null,
        ),
      ));
      if (isVoices) {
        // Possibly hundreds of roles: a lazy grid, not a row.
        slivers.add(SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 120,
              mainAxisExtent: 148,
            ),
            itemCount: entries.length,
            itemBuilder: (_, i) => _EntryCard(
              key: ValueKey(entries[i].id),
              entry: entries[i],
              category: section.category,
              favorites: _sort == _VoiceSort.favorites
                  ? _favoritesCache[entries[i].id]
                  : null,
            ),
          ),
        ));
      } else {
        slivers.add(SliverToBoxAdapter(
          child: SizedBox(
            height: section.category == 'person' ? 148 : 218,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemExtent: 112,
              itemCount: entries.length,
              itemBuilder: (_, i) => _EntryCard(
                key: ValueKey(entries[i].id),
                entry: entries[i],
                category: section.category,
              ),
            ),
          ),
        ));
      }
    }
    if (slivers.isEmpty) {
      slivers.add(SliverToBoxAdapter(child: showNoContent()));
    }
    return slivers;
  }

  String _sectionTitle(_SectionId id) => switch (id) {
        _SectionId.animeography => S.current.Fch_Animeography,
        _SectionId.mangaography => S.current.Fch_Mangaography,
        _SectionId.voiceActors => S.current.Fch_Voice_Actors,
        _SectionId.voiceRoles => S.current.Fch_Voice_Roles,
        _SectionId.animeStaff => S.current.Fch_Anime_Staff,
        _SectionId.publishedManga => S.current.Fch_Published_Manga,
      };

  Widget _sortButton() {
    String label(_VoiceSort s) => switch (s) {
          _VoiceSort.recent => S.current.Fch_Sort_Recent,
          _VoiceSort.favorites => S.current.Fch_Sort_Favorites,
          _VoiceSort.title => S.current.Fch_Sort_Title,
        };
    return AppPopupMenu<_VoiceSort>(
      tooltip: S.current.Fch_Sort,
      icon: const Icon(Icons.sort),
      onSelected: _setSort,
      itemBuilder: (_) => [
        for (final s in _VoiceSort.values)
          AppMenuItem<_VoiceSort>(
            value: s,
            label: label(s),
            selected: s == _sort,
          ),
      ],
    );
  }
}

// =============================================================================
// Widgets
// =============================================================================

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    Widget bar(double w, double h, {double radius = 6}) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(radius),
          ),
        );
    return ShimmerColor(
      SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Circular portrait matching _Gallery height & size.
              SizedBox(
                height: 220,
                child: Center(
                  child: Container(
                    width: 196,
                    height: 196,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              // Name, alternate name, and favorites pill.
              Center(
                child: Column(
                  children: [
                    bar(190, 24),
                    const SizedBox(height: 8),
                    bar(110, 16),
                    const SizedBox(height: 12),
                    bar(84, 30, radius: 999),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              // Biography heading & lines.
              bar(120, 20),
              const SizedBox(height: 12),
              bar(double.infinity, 14),
              const SizedBox(height: 8),
              bar(double.infinity, 14),
              const SizedBox(height: 8),
              bar(220, 14),
              const SizedBox(height: 28),
              // Appearances / roles heading & card strip.
              bar(160, 18),
              const SizedBox(height: 12),
              SizedBox(
                height: 176,
                child: Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Container(
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: color,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            bar(76, 12),
                            const SizedBox(height: 5),
                            bar(54, 10),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Name, alternate name, picture carousel and favorites.
class _Header extends StatelessWidget {
  final _Profile profile;
  final ValueNotifier<List<String>> pictures;
  final GlobalKey? nameKey;
  final String heroPrefix;

  const _Header({
    required this.profile,
    required this.pictures,
    this.nameKey,
    this.heroPrefix = 'gallery',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        _Gallery(pictures: pictures, heroPrefix: heroPrefix),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            children: [
              Text(
                profile.name,
                key: nameKey,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (profile.alternateName.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  profile.alternateName,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
              if (profile.favorites != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.favorite_border_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        NumberFormat.decimalPattern().format(profile.favorites!),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Circular picture carousel (auto-plays, tap to zoom). It owns its page
/// controller and timer, so a page change repaints only this widget.
class _Gallery extends StatefulWidget {
  final ValueNotifier<List<String>> pictures;
  final String heroPrefix;

  const _Gallery({required this.pictures, this.heroPrefix = 'gallery'});

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  final PageController _controller = PageController(viewportFraction: 0.55);
  Timer? _timer;
  int _index = 0;
  int? _previewIndex;

  @override
  void initState() {
    super.initState();
    widget.pictures.addListener(_restart);
    _restart();
  }

  @override
  void dispose() {
    widget.pictures.removeListener(_restart);
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    final count = widget.pictures.value.length;
    if (count <= 1) return;
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_controller.hasClients || _previewIndex != null) return;
      _controller.animateToPage(
        (_index + 1) % count,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<List<String>>(
      valueListenable: widget.pictures,
      builder: (context, pictures, _) {
        if (pictures.isEmpty) {
          return SizedBox(
            height: 220,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  shape: BoxShape.circle,
                ),
                child: SizedBox(
                  width: 196,
                  height: 196,
                  child: Center(
                    child: Icon(
                      Icons.person,
                      size: 64,
                      color: emptyAvatarIconColor(context),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        final heroTags = [
          for (var i = 0; i < pictures.length; i++) '${widget.heroPrefix}-$i',
        ];
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final placeholderProviders = [
          for (final p in pictures)
            AppImage.provider(
              p,
              logicalWidth: 196,
              logicalHeight: 196,
              devicePixelRatio: dpr,
              fit: BoxFit.cover,
            ),
        ];
        return GestureDetector(
          onTap: () {
            setState(() => _previewIndex = _index);
            zoomInImageList(
              context,
              pictures,
              _index,
              heroTags,
              placeholderProviders,
              (next) {
                if (!mounted) return;
                setState(() {
                  _index = next;
                  _previewIndex = next;
                });
                if (_controller.hasClients) {
                  _controller.jumpToPage(next);
                }
              },
              () {
                if (mounted) {
                  setState(() => _previewIndex = null);
                }
              },
            );
          },
          child: SizedBox(
            height: 220,
            child: PageView.builder(
              controller: _controller,
              itemCount: pictures.length,
              onPageChanged: (i) => _index = i,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.all(12),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Opacity(
                      opacity: _previewIndex == i ? 0.0 : 1.0,
                      child: Hero(
                        tag: heroTags[i],
                        placeholderBuilder: (context, heroSize, child) =>
                            _previewIndex == i
                                ? SizedBox.fromSize(size: heroSize)
                                : child,
                        child: ClipOval(
                          child: AppImage(
                            url: pictures[i],
                            width: 196,
                            height: 196,
                            fit: BoxFit.cover,
                            alignment: const Alignment(0, -0.5),
                            placeholderColor: scheme.surfaceContainerHighest,
                            errorWidget: (_) => ColoredBox(
                              color: scheme.surfaceContainerHighest,
                              child: Icon(
                                Icons.person,
                                size: 64,
                                color: emptyAvatarIconColor(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final int count;
  final Widget? trailing;
  final ValueListenable<(int, int)?>? progress;

  const _SectionHeader({
    required this.title,
    required this.count,
    this.trailing,
    this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: title,
                    children: [
                      TextSpan(
                        text: '  ${NumberFormat.decimalPattern().format(count)}',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (trailing case final t?) t,
            ],
          ),
          if (progress != null)
            ValueListenableBuilder<(int, int)?>(
              valueListenable: progress!,
              builder: (context, value, _) {
                if (value == null) return const SizedBox.shrink();
                final (done, total) = value;
                return Padding(
                  padding: const EdgeInsets.only(right: 12, bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        S.current.Fch_Sorting_Progress(done, total),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      LinearProgressIndicator(value: total == 0 ? null : done / total),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// One related title or person: a round picture for people, a poster for
/// anime and manga.
class _EntryCard extends StatelessWidget {
  final _Entry entry;
  final String category;
  final int? favorites;

  const _EntryCard({
    super.key,
    required this.entry,
    required this.category,
    this.favorites,
  });

  bool get _isPerson => category == 'character' || category == 'person';

  void _open(BuildContext context) {
    if (_isPerson) {
      gotoPage(
        context: context,
        newPage: CharacterScreen(id: entry.id, category: category),
      );
    } else {
      gotoPage(
        context: context,
        newPage: ContentDetailedScreen(
          category: category,
          id: entry.id,
          node: Anime(
            id: entry.id,
            title: entry.title,
            imageUrl: entry.image ?? '',
            score: 0,
            members: 0,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final Widget picture = _isPerson
        ? (RoundAvatar.isPlaceholderUrl(entry.image)
            ? SizedBox.square(
                dimension: 84,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Icon(
                      Icons.person,
                      size: 42,
                      color: emptyAvatarIconColor(context),
                    ),
                  ),
                ),
              )
            : RoundAvatar(url: entry.image, size: 84))
        : ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: AppImage(
              url: entry.image,
              width: 96,
              height: 136,
              fit: BoxFit.cover,
              placeholderColor: scheme.surfaceContainerHighest,
              errorWidget: (_) => ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: Icon(Icons.image_not_supported_outlined, color: muted),
              ),
            ),
          );
    final subtitle = favorites != null
        ? NumberFormat.compact().format(favorites)
        : entry.subtitle;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _open(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          children: [
            picture,
            const SizedBox(height: 6),
            Text(
              entry.title,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium,
            ),
            if (subtitle != null && subtitle.isNotEmpty)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (favorites != null) ...[
                    Icon(Icons.favorite, size: 10, color: scheme.error),
                    const SizedBox(width: 3),
                  ],
                  Flexible(
                    child: Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(color: muted),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

final RegExp _aboutSpoilerRe = RegExp(
  r'(?:\[Spoiler\]|<<<S>>>)\s*([\s\S]*?)\s*(?:\[/Spoiler\]|<<<E>>>)',
  caseSensitive: false,
);

/// Renders character/person About text with compact spoiler toggle buttons
/// (plus a top "Show all spoilers" / "Hide all spoilers" toggle when 2+
/// spoilers exist) and linkified URLs / social handles.
class _AboutContent extends StatefulWidget {
  final String text;
  final TextStyle? style;

  const _AboutContent({required this.text, this.style});

  @override
  State<_AboutContent> createState() => _AboutContentState();
}

class _AboutContentState extends State<_AboutContent> {
  final Set<int> _openSpoilers = {};

  List<({bool spoiler, String body})> _parseSegments() {
    final segments = <({bool spoiler, String body})>[];
    var cursor = 0;
    for (final match in _aboutSpoilerRe.allMatches(widget.text)) {
      if (match.start > cursor) {
        final plain = widget.text.substring(cursor, match.start).trim();
        if (plain.isNotEmpty) segments.add((spoiler: false, body: plain));
      }
      final body = (match.group(1) ?? '').trim();
      if (body.isNotEmpty) segments.add((spoiler: true, body: body));
      cursor = match.end;
    }
    if (cursor < widget.text.length) {
      final tail = widget.text.substring(cursor).trim();
      if (tail.isNotEmpty) segments.add((spoiler: false, body: tail));
    }
    return segments;
  }

  @override
  Widget build(BuildContext context) {
    final segments = _parseSegments();
    if (segments.isEmpty) return const SizedBox.shrink();
    if (segments.length == 1 && !segments.first.spoiler) {
      return _LinkifiedAboutText(text: segments.first.body, style: widget.style);
    }

    final spoilerIndices = [
      for (var i = 0; i < segments.length; i++)
        if (segments[i].spoiler) i,
    ];
    final allOpen = spoilerIndices.isNotEmpty &&
        spoilerIndices.every(_openSpoilers.contains);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (spoilerIndices.length >= 2) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _SpoilerToggleButton(
              expanded: allOpen,
              label: allOpen ? 'Hide all spoilers' : 'Show all spoilers',
              onTap: () => setState(() {
                if (allOpen) {
                  _openSpoilers.clear();
                } else {
                  _openSpoilers.addAll(spoilerIndices);
                }
              }),
            ),
          ),
          const SizedBox(height: 4),
        ],
        for (var i = 0; i < segments.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          if (segments[i].spoiler)
            _SpoilerBlock(
              text: segments[i].body,
              style: widget.style,
              expanded: _openSpoilers.contains(i),
              onToggle: () => setState(() {
                if (!_openSpoilers.remove(i)) _openSpoilers.add(i);
              }),
            )
          else
            _LinkifiedAboutText(text: segments[i].body, style: widget.style),
        ],
      ],
    );
  }
}

class _SpoilerToggleButton extends StatelessWidget {
  final bool expanded;
  final String label;
  final VoidCallback onTap;

  const _SpoilerToggleButton({
    required this.expanded,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
      ),
      onPressed: onTap,
      icon: Icon(
        expanded ? Icons.visibility_off : Icons.visibility,
        size: 16,
      ),
      label: Text(label),
    );
  }
}

class _SpoilerBlock extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final bool expanded;
  final VoidCallback onToggle;

  const _SpoilerBlock({
    required this.text,
    required this.expanded,
    required this.onToggle,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final name = S.current.Fc_Spoiler;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SpoilerToggleButton(
          expanded: expanded,
          label: expanded
              ? S.current.Fc_Spoiler_Hide(name)
              : S.current.Fc_Spoiler_Show(name),
          onTap: onToggle,
        ),
        SmoothCollapse(
          expanded: expanded,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _LinkifiedAboutText(text: text, style: style),
          ),
        ),
      ],
    );
  }
}

final RegExp _aboutLinkRe = RegExp(
  r'\[([^\]]+)\]\((https?://[^\s)]+)\)|(https?://[^\s)\]]+)|((?:Twitter|X|Instagram|TikTok|YouTube)(?:\s*\([^)]*\))?\s*:\s*)(@[A-Za-z0-9_.-]+(?:[ \t]*,[ \t\r\n]*@[A-Za-z0-9_.-]+)*)',
  caseSensitive: false,
);
final RegExp _singleAtHandleRe = RegExp(r'@([A-Za-z0-9_.-]+)');
final RegExp _danglingHtmlTagRe = RegExp(r'\s*<[a-zA-Z][^>]*$');

/// Strips any trailing incomplete HTML tag (e.g. dangling `<div` from jikan-edge).
String sanitizeAboutText(String raw) => raw.replaceFirst(_danglingHtmlTagRe, '').trimRight();

/// Builds the canonical profile URL for a social handle under [platformLabel].
String socialHandleUrl(String platformLabel, String handle) {
  final lower = platformLabel.toLowerCase();
  if (lower.startsWith('instagram')) return 'https://www.instagram.com/$handle';
  if (lower.startsWith('tiktok')) return 'https://www.tiktok.com/@$handle';
  if (lower.startsWith('youtube')) return 'https://www.youtube.com/@$handle';
  return 'https://x.com/$handle';
}

/// Tokenizes [text] into plain segments and clickable links (`[label](url)` links,
/// bare URLs, plus single or comma-separated social handle mentions such as
/// `X (Music): @handle`).
List<({String text, String? url})> parseAboutLinks(String text) {
  final cleaned = sanitizeAboutText(text);
  final out = <({String text, String? url})>[];
  var cursor = 0;
  for (final match in _aboutLinkRe.allMatches(cleaned)) {
    if (match.start > cursor) {
      out.add((text: cleaned.substring(cursor, match.start), url: null));
    }
    final mdLabel = match.group(1);
    final mdUrl = match.group(2);
    final fullUrl = match.group(3);
    if (mdLabel != null && mdUrl != null) {
      out.add((text: mdLabel, url: mdUrl));
    } else if (fullUrl != null) {
      out.add((text: fullUrl, url: fullUrl));
    } else {
      final prefix = match.group(4) ?? '';
      final handlesPart = match.group(5) ?? '';
      if (prefix.isNotEmpty) out.add((text: prefix, url: null));
      var subCursor = 0;
      for (final hMatch in _singleAtHandleRe.allMatches(handlesPart)) {
        if (hMatch.start > subCursor) {
          out.add((text: handlesPart.substring(subCursor, hMatch.start), url: null));
        }
        var rawToken = hMatch.group(0)!;
        var handle = hMatch.group(1)!;
        var trailing = '';
        while (handle.endsWith('.')) {
          handle = handle.substring(0, handle.length - 1);
          rawToken = rawToken.substring(0, rawToken.length - 1);
          trailing = '.$trailing';
        }
        if (handle.isNotEmpty) {
          out.add((text: rawToken, url: socialHandleUrl(prefix, handle)));
        } else {
          out.add((text: rawToken, url: null));
        }
        if (trailing.isNotEmpty) out.add((text: trailing, url: null));
        subCursor = hMatch.end;
      }
      if (subCursor < handlesPart.length) {
        out.add((text: handlesPart.substring(subCursor), url: null));
      }
    }
    cursor = match.end;
  }
  if (cursor < cleaned.length) {
    out.add((text: cleaned.substring(cursor), url: null));
  }
  return out;
}

/// Selectable text that turns URLs and `Twitter/X/Instagram/TikTok/YouTube: @handle`
/// mentions (including comma-separated lists) into tappable links, properly disposing
/// its [TapGestureRecognizer]s.
class _LinkifiedAboutText extends StatefulWidget {
  final String text;
  final TextStyle? style;

  const _LinkifiedAboutText({required this.text, this.style});

  @override
  State<_LinkifiedAboutText> createState() => _LinkifiedAboutTextState();
}

class _LinkifiedAboutTextState extends State<_LinkifiedAboutText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    final linkColor = Theme.of(context).colorScheme.primary;
    final linkStyle = (widget.style ?? const TextStyle()).copyWith(
      color: linkColor,
      decoration: TextDecoration.underline,
      decorationColor: linkColor,
    );

    final spans = <InlineSpan>[];
    for (final token in parseAboutLinks(widget.text)) {
      if (token.url != null) {
        final target = token.url!;
        final recognizer = TapGestureRecognizer()
          ..onTap = () => openLink(context, target);
        _recognizers.add(recognizer);
        spans.add(TextSpan(text: token.text, style: linkStyle, recognizer: recognizer));
      } else {
        spans.add(TextSpan(text: token.text));
      }
    }

    return SelectionArea(
      child: Text.rich(
        TextSpan(style: widget.style, children: spans),
      ),
    );
  }
}


// =============================================================================
// Redesigned Person (VA / Staff) widgets
// =============================================================================

/// Collapsible Biography block (collapsed by default to 4 lines with
/// "Show more" / "Show less"). Links are parsed cleanly before truncation so
/// cut-off markdown hrefs never show raw syntax.
class _PersonBiography extends StatefulWidget {
  final String about;

  const _PersonBiography({required this.about});

  @override
  State<_PersonBiography> createState() => _PersonBiographyState();
}

class _PersonBiographyState extends State<_PersonBiography> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      height: 1.5,
    );
    final plainPreview = widget.about
        .replaceAll(RegExp(r'\[/?Spoiler\]', caseSensitive: false), '')
        .trim();
    final previewTokens = parseAboutLinks(plainPreview);
    final previewPlainText =
        previewTokens.map((t) => t.text).join();
    final encodedForTranslation = widget.about
        .replaceAll(RegExp(r'\[Spoiler\]', caseSensitive: false), '<<<S>>>')
        .replaceAll(RegExp(r'\[/Spoiler\]', caseSensitive: false), '<<<E>>>');
    final hasSpoiler = widget.about.toLowerCase().contains('[spoiler]');
    final fontSize = bodyStyle?.fontSize ?? 14.0;
    final lineHeight = MediaQuery.textScalerOf(context).scale(fontSize) *
        (bodyStyle?.height ?? 1.5);
    final collapsedHeight = lineHeight * 4;
    final fadeBg = theme.scaffoldBackgroundColor;

    final fullContent = SizedBox(
      width: double.infinity,
      child: TranslatorWidget(
        content: encodedForTranslation,
        reversed: true,
        builder: (context, text) => _AboutContent(
          text: text,
          style: bodyStyle,
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : double.infinity;
        final painter = TextPainter(
          text: TextSpan(text: previewPlainText, style: bodyStyle),
          maxLines: 4,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: maxWidth);
        final isLong = hasSpoiler || painter.didExceedMaxLines;
        painter.dispose();
        final collapsed = isLong && !_expanded;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              S.current.Fch_Biography,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Stack(
              children: [
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  clipBehavior: Clip.hardEdge,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: collapsed ? collapsedHeight : double.infinity,
                    ),
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: fullContent,
                    ),
                  ),
                ),
                if (isLong)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: lineHeight * 0.9,
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 180),
                        opacity: collapsed ? 1.0 : 0.0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                fadeBg.withValues(alpha: 0.0),
                                fadeBg,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (isLong) ...[
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _expanded ? 'Show less' : 'Show more',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          _expanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Reference-style grouped Voice Acting Role card: rounded portrait on left,
/// MAIN / SUPPORTING badge, character name, and single anime (`>`) or
/// expandable multi-series accordion (`N Series` + `v`).
class _VoiceRoleCard extends StatefulWidget {
  final _Entry entry;
  final int? favorites;

  const _VoiceRoleCard({
    super.key,
    required this.entry,
    this.favorites,
  });

  @override
  State<_VoiceRoleCard> createState() => _VoiceRoleCardState();
}

class _VoiceRoleCardState extends State<_VoiceRoleCard> {
  bool _expanded = false;

  void _openCharacter() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CharacterScreen(
          id: widget.entry.id,
          category: 'character',
        ),
      ),
    );
  }

  void _openAnime(_VoiceAnimeSeries series) {
    final animeId = series.animeId;
    if (animeId == null) {
      _openCharacter();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ContentDetailedScreen(
          id: animeId,
          category: 'anime',
          node: Anime(
            id: animeId,
            title: series.title,
            imageUrl: series.image ?? '',
            score: 0,
            members: 0,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entry = widget.entry;
    final series = entry.series;
    final multiSeries = series.length > 1;
    final roleText = (entry.subtitle ?? '').trim();
    final isMain = roleText.toLowerCase() == 'main';
    final subLabel = multiSeries
        ? '${series.length} Series'
        : (series.isNotEmpty ? series.first.title : (entry.anime ?? ''));
    final favLabel = widget.favorites != null
        ? NumberFormat.compact().format(widget.favorites)
        : null;

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            key: ValueKey('voice-role-main-${entry.id}'),
            onTap: multiSeries
                ? () => setState(() => _expanded = !_expanded)
                : (series.isNotEmpty
                    ? () => _openAnime(series.first)
                    : _openCharacter),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('voice-role-avatar-${entry.id}'),
                      onTap: _openCharacter,
                      child: SizedBox.square(
                        dimension: 56,
                        child: !RoundAvatar.isPlaceholderUrl(entry.image)
                            ? AppImage(
                                url: entry.image,
                                width: 56,
                                height: 56,
                                fit: BoxFit.cover,
                                alignment: const Alignment(0, -0.5),
                                placeholderColor: scheme.surfaceContainerHighest,
                                errorWidget: (_) => const PersonPlaceholder(),
                              )
                            : const PersonPlaceholder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (roleText.isNotEmpty) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isMain
                                  ? scheme.surfaceContainerHighest
                                  : scheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              roleText.toUpperCase(),
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                                color: isMain
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                        Text(
                          entry.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (subLabel.isNotEmpty || favLabel != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (subLabel.isNotEmpty) subLabel,
                              if (favLabel != null) '♥ $favLabel',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (multiSeries)
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  else
                    Icon(
                      Icons.chevron_right_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                ],
              ),
            ),
          ),
          if (multiSeries)
            SmoothCollapse(
              expanded: _expanded,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Divider(
                    height: 1,
                    color: scheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  for (final s in series)
                    InkWell(
                      onTap: () => _openAnime(s),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: SizedBox(
                                width: 32,
                                height: 44,
                                child: s.image != null
                                    ? AppImage(
                                        url: s.image,
                                        width: 32,
                                        height: 44,
                                        fit: BoxFit.cover,
                                        placeholderColor:
                                            scheme.surfaceContainerHighest,
                                        errorWidget: (_) => ColoredBox(
                                          color: scheme.surfaceContainerHighest,
                                          child: Icon(
                                            Icons.movie_outlined,
                                            size: 16,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      )
                                    : ColoredBox(
                                        color: scheme.surfaceContainerHighest,
                                        child: Icon(
                                          Icons.movie_outlined,
                                          size: 16,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    s.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  if ((s.role ?? '').isNotEmpty)
                                    Text(
                                      s.role!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
