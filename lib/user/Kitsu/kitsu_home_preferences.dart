import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show HomePageTileSize;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuMediaQuery;
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart' show KitsuMediaFormat;
import 'package:shared_preferences/shared_preferences.dart';

/// Kinds of Kitsu home section. Saved by name: a kind a later build drops is skipped on load.
enum KitsuHomeSectionType {
  /// The user's current titles with their next episode (chapter), "✓ Episode N" in one tap.
  upNext,

  /// The episodes of the user's current and planned anime over the seven days from today,
  /// from Kitsu's `nextRelease` and the air dates of the latest episodes.
  airingWeek,

  /// Kitsu's trending titles.
  trending,

  /// What the people the user follows are trending on.
  followingTrending,

  /// The anime of the current season, most followed first.
  thisSeason,

  /// The anime of the next season, most followed first.
  nextSeason,

  /// Kitsu's best rated titles.
  topRated,

  /// Kitsu's most popular titles.
  popular,

  /// The most followed titles not released yet.
  upcoming,

  /// The titles airing (publishing) now, most followed first.
  airing,

  /// "Trending in <category>" for two of the user's favourite categories.
  favouriteCategories,

  /// The site's latest reactions (Kitsu's short reviews).
  reactions,

  /// The titles of the user's library updated last.
  recentlyUpdated,

  /// The latest posts of the people the user follows.
  following,

  /// The latest posts of the Kitsu News Network.
  news;

  /// The media types the section can show (one: no choice in the settings).
  List<String> get categories => switch (this) {
        upNext ||
        trending ||
        followingTrending ||
        topRated ||
        popular ||
        upcoming ||
        airing ||
        favouriteCategories ||
        recentlyUpdated =>
          const ['anime', 'manga'],
        _ => const ['anime'],
      };

  /// Whether the settings offer a subtype filter ([KitsuHomeFilter]).
  bool get filtered => this == topRated || this == popular || this == upcoming || this == airing;

  /// Whether the section reads the user's Kitsu account (hidden when signed out).
  bool get personal =>
      this == upNext ||
      this == airingWeek ||
      this == followingTrending ||
      this == favouriteCategories ||
      this == recentlyUpdated ||
      this == following;

  /// Name of the kind of section in the home settings.
  String get label {
    final s = S.current;
    return switch (this) {
      upNext => s.Alh_Type_Up_Next,
      airingWeek => s.Alh_Type_Airing_Week,
      trending => s.Alh_Type_Trending,
      followingTrending => s.Kitsu_Following_Trending,
      thisSeason => s.Alh_Type_This_Season,
      nextSeason => s.Ahx_Sec_Next_Season,
      topRated => s.Alh_Type_Top,
      popular => s.Alh_Type_Popular,
      upcoming => s.Alh_Type_Upcoming,
      airing => s.Kho_Type_Airing,
      favouriteCategories => s.Kho_Type_Favourite_Categories,
      reactions => s.Kr_Recent_Reactions,
      recentlyUpdated => s.Alh_Type_Recent,
      following => s.Ahx_Sec_Following,
      news => s.Hw_Sec_News,
    };
  }

  IconData get icon => switch (this) {
        upNext => Icons.play_circle_outline_rounded,
        airingWeek => Icons.view_week_outlined,
        trending => Icons.trending_up,
        followingTrending => Icons.group_outlined,
        thisSeason => Icons.wb_sunny_outlined,
        nextSeason => Icons.event_outlined,
        topRated => Icons.star,
        popular => Icons.local_fire_department_outlined,
        upcoming => Icons.upcoming,
        airing => Icons.live_tv_outlined,
        favouriteCategories => Icons.category_outlined,
        reactions => Icons.chat_bubble_outline_rounded,
        recentlyUpdated => Icons.history_rounded,
        following => Icons.people_alt_outlined,
        news => Icons.newspaper_outlined,
      };
}

/// The subtype a catalogue section is narrowed to (Kitsu's `filter[subtype]`).
enum KitsuHomeFilter {
  all(null, null),
  tv('anime', 'TV'),
  movie('anime', 'movie'),
  ova('anime', 'OVA'),
  ona('anime', 'ONA'),
  special('anime', 'special'),
  manga('manga', 'manga'),
  novel('manga', 'novel'),
  oneShot('manga', 'oneshot'),
  manhwa('manga', 'manhwa'),
  manhua('manga', 'manhua');

  const KitsuHomeFilter(this.category, this.subtype);

  /// The media type the filter applies to; null for [all].
  final String? category;

  /// Kitsu's subtype word; null for [all].
  final String? subtype;

  /// The filters offered for [category].
  static List<KitsuHomeFilter> of(String category) => [
        for (final f in values)
          if (f.category == null || f.category == category) f,
      ];

  /// [query] narrowed to this filter.
  KitsuMediaQuery apply(KitsuMediaQuery query) => subtype == null
      ? query
      : KitsuMediaQuery(isAnime: query.isAnime, filters: {...query.filters, 'subtype': subtype!}, sort: query.sort);

  String get label {
    final s = S.current;
    return switch (this) {
      all => s.Alh_Format_All,
      tv => s.Alh_Format_Tv,
      movie => s.Alh_Format_Movie,
      ova => s.Alh_Format_Ova,
      ona => s.Alh_Format_Ona,
      special => s.Alh_Format_Special,
      manga => s.Alh_Format_Manga,
      novel => s.Alh_Format_Novel,
      oneShot => s.Alh_Format_One_Shot,
      manhwa => s.Alh_Format_Manhwa,
      manhua => s.Alh_Format_Manhua,
    };
  }
}

/// Bounds of the item count of a section (a Kitsu JSON:API page holds 20 at most).
const int kKitsuHomeMinItems = 5;
const int kKitsuHomeMaxItems = 20;

/// The media type label of the home settings ("Anime", "Manga").
String kitsuCategoryLabel(String category) =>
    category == 'manga' ? S.current.Hw_Genres_Manga : S.current.Hw_Genres_Anime;

/// Kitsu's season of [now] (`winter` from January, `spring` from April…) and its year.
(String, int) kitsuSeasonOf(DateTime now) {
  const seasons = ['winter', 'spring', 'summer', 'fall'];
  return (seasons[(now.month - 1) ~/ 3], now.year);
}

/// The season after [season] of [year].
(String, int) kitsuNextSeason(String season, int year) => switch (season) {
      'winter' => ('spring', year),
      'spring' => ('summer', year),
      'summer' => ('fall', year),
      _ => ('winter', year + 1),
    };

/// One section of the Kitsu home.
@immutable
class KitsuHomeSection {
  final KitsuHomeSectionType type;

  /// `anime` or `manga` (one of [KitsuHomeSectionType.categories]).
  final String category;
  final KitsuHomeFilter filter;
  final bool enabled;
  final int itemCount;
  final String? customTitle;

  const KitsuHomeSection({
    required this.type,
    this.category = 'anime',
    this.filter = KitsuHomeFilter.all,
    this.enabled = true,
    this.itemCount = 15,
    this.customTitle,
  });

  bool get isManga => category == 'manga';

  KitsuHomeSection copyWith({
    KitsuHomeSectionType? type,
    String? category,
    KitsuHomeFilter? filter,
    bool? enabled,
    int? itemCount,
    String? Function()? customTitle,
  }) =>
      KitsuHomeSection(
        type: type ?? this.type,
        category: category ?? this.category,
        filter: filter ?? this.filter,
        enabled: enabled ?? this.enabled,
        itemCount: itemCount ?? this.itemCount,
        customTitle: customTitle == null ? this.customTitle : customTitle(),
      );

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'category': category,
        if (filter != KitsuHomeFilter.all) 'filter': filter.name,
        'enabled': enabled,
        'itemCount': itemCount,
        if (customTitle != null) 'customTitle': customTitle,
      };

  /// Null for a kind of section this build does not know. A media type the kind does not offer
  /// becomes its first one; a filter of another media type (or unknown) becomes "all".
  static KitsuHomeSection? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final type = KitsuHomeSectionType.values.where((t) => t.name == json['type']).firstOrNull;
    if (type == null) return null;
    final saved = json['category'];
    final category = saved is String && type.categories.contains(saved) ? saved : type.categories.first;
    final filter = KitsuHomeFilter.values.where((f) => f.name == json['filter']).firstOrNull;
    final title = json['customTitle'];
    return KitsuHomeSection(
      type: type,
      category: category,
      filter: type.filtered && filter != null && (filter.category == null || filter.category == category)
          ? filter
          : KitsuHomeFilter.all,
      enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
      itemCount: ((json['itemCount'] as num?)?.toInt() ?? 15).clamp(kKitsuHomeMinItems, kKitsuHomeMaxItems),
      customTitle: title is String && title.trim().isNotEmpty ? title : null,
    );
  }

  /// The season of [KitsuHomeSectionType.thisSeason] (or the next one) as `(season, year)`.
  (String, int) season(DateTime now) {
    final current = kitsuSeasonOf(now);
    return type == KitsuHomeSectionType.nextSeason ? kitsuNextSeason(current.$1, current.$2) : current;
  }

  /// The Kitsu catalogue search of a catalogue section (seasons, top rated, popular,
  /// upcoming, airing) with its filter; null for the other kinds. [now] places the seasons.
  KitsuMediaQuery? query(DateTime now) {
    final anime = !isManga;
    final KitsuMediaQuery? base = switch (type) {
      KitsuHomeSectionType.thisSeason || KitsuHomeSectionType.nextSeason => () {
          final (name, year) = season(now);
          return KitsuMediaQuery(isAnime: true, filters: {'season': name, 'seasonYear': '$year'}, sort: '-userCount');
        }(),
      KitsuHomeSectionType.topRated => KitsuMediaQuery(isAnime: anime, sort: 'ratingRank'),
      KitsuHomeSectionType.popular => KitsuMediaQuery(isAnime: anime, sort: 'popularityRank'),
      KitsuHomeSectionType.upcoming =>
        KitsuMediaQuery(isAnime: anime, filters: const {'status': 'upcoming'}, sort: '-userCount'),
      KitsuHomeSectionType.airing =>
        KitsuMediaQuery(isAnime: anime, filters: const {'status': 'current'}, sort: '-userCount'),
      _ => null,
    };
    return base == null ? null : filter.apply(base);
  }

  /// The title of the section in the app language (read at each build); [now] places the
  /// seasons.
  String defaultTitle({DateTime? now}) {
    final s = S.current;
    final manga = isManga;
    final base = switch (type) {
      KitsuHomeSectionType.upNext => manga ? s.Kr_Quick_Update_Manga : s.Kr_Quick_Update,
      KitsuHomeSectionType.airingWeek => s.Alh_Type_Airing_Week,
      KitsuHomeSectionType.trending => manga ? s.Kitsu_Trending_Manga : s.Kitsu_Trending,
      KitsuHomeSectionType.followingTrending =>
        manga ? s.Kho_Following_Trending_Manga : s.Kitsu_Following_Trending,
      KitsuHomeSectionType.thisSeason || KitsuHomeSectionType.nextSeason => _seasonTitle(now ?? DateTime.now()),
      KitsuHomeSectionType.topRated => manga ? s.Alh_Top_Manga : s.Alh_Top_Anime,
      KitsuHomeSectionType.popular => manga ? s.Alh_Popular_Manga : s.Alh_Popular_Anime,
      KitsuHomeSectionType.upcoming => manga ? s.Alh_Upcoming_Manga : s.Alh_Upcoming_Anime,
      KitsuHomeSectionType.airing => manga ? s.Kitsu_Row_Publishing : s.Kitsu_Row_Airing,
      KitsuHomeSectionType.favouriteCategories =>
        manga ? s.Kho_Favourite_Categories_Manga : s.Kho_Type_Favourite_Categories,
      KitsuHomeSectionType.reactions => s.Kr_Recent_Reactions,
      KitsuHomeSectionType.recentlyUpdated => manga ? s.Alh_Recent_Manga : s.Alh_Recent_Anime,
      KitsuHomeSectionType.following => s.Ahx_Sec_Following,
      KitsuHomeSectionType.news => s.Hw_Sec_News,
    };
    return filter == KitsuHomeFilter.all ? base : s.Alh_With_Filter(base, filter.label);
  }

  String _seasonTitle(DateTime now) {
    final (name, year) = season(now);
    return S.current.Ahx_Season_Title(KitsuMediaFormat.season(name.toUpperCase(), null), '$year');
  }

  String displayTitle({DateTime? now}) {
    final custom = customTitle;
    return custom != null && custom.isNotEmpty ? custom : defaultTitle(now: now);
  }

  @override
  bool operator ==(Object other) =>
      other is KitsuHomeSection &&
      other.type == type &&
      other.category == category &&
      other.filter == filter &&
      other.enabled == enabled &&
      other.itemCount == itemCount &&
      other.customTitle == customTitle;

  @override
  int get hashCode => Object.hash(type, category, filter, enabled, itemCount, customTitle);

  @override
  String toString() => 'KitsuHomeSection(${type.name}, $category, ${filter.name}, $enabled, $itemCount)';
}

/// The layout of the Kitsu home: its sections in order and the size of the cards. Kitsu's own
/// setting, saved under [storageKey]: MyAnimeList's home layout is never read.
@immutable
class KitsuHomePreferences {
  final List<KitsuHomeSection> sections;
  final HomePageTileSize tileSize;

  KitsuHomePreferences({List<KitsuHomeSection>? sections, this.tileSize = HomePageTileSize.l})
      : sections = List.unmodifiable(sections ?? defaultSections);

  static const String storageKey = 'kitsu_home_preferences';

  /// The default home, in Kitsu's own order: the Quick update and the week first, the trends
  /// (everyone's, then the people the user follows'), the season, the user's categories, the
  /// people the user follows, then the charts, the reactions and the news.
  static const List<KitsuHomeSection> defaultSections = [
    KitsuHomeSection(type: KitsuHomeSectionType.upNext),
    KitsuHomeSection(type: KitsuHomeSectionType.airingWeek),
    KitsuHomeSection(type: KitsuHomeSectionType.trending),
    KitsuHomeSection(type: KitsuHomeSectionType.followingTrending),
    KitsuHomeSection(type: KitsuHomeSectionType.thisSeason),
    KitsuHomeSection(type: KitsuHomeSectionType.favouriteCategories, itemCount: 10),
    KitsuHomeSection(type: KitsuHomeSectionType.following, itemCount: 5),
    KitsuHomeSection(type: KitsuHomeSectionType.nextSeason),
    KitsuHomeSection(type: KitsuHomeSectionType.upNext, category: 'manga'),
    KitsuHomeSection(type: KitsuHomeSectionType.trending, category: 'manga'),
    KitsuHomeSection(type: KitsuHomeSectionType.topRated),
    KitsuHomeSection(type: KitsuHomeSectionType.popular),
    KitsuHomeSection(type: KitsuHomeSectionType.upcoming),
    KitsuHomeSection(type: KitsuHomeSectionType.airing, enabled: false),
    KitsuHomeSection(type: KitsuHomeSectionType.recentlyUpdated, enabled: false),
    KitsuHomeSection(type: KitsuHomeSectionType.reactions, itemCount: 10),
    KitsuHomeSection(type: KitsuHomeSectionType.news, itemCount: 5),
  ];

  List<KitsuHomeSection> get enabledSections => [
        for (final s in sections)
          if (s.enabled) s,
      ];

  KitsuHomePreferences copyWith({List<KitsuHomeSection>? sections, HomePageTileSize? tileSize}) =>
      KitsuHomePreferences(sections: sections ?? this.sections, tileSize: tileSize ?? this.tileSize);

  /// The layout with the section at [oldIndex] moved to [newIndex] (the index of
  /// [ReorderableListView.onReorder], counted before the removal).
  KitsuHomePreferences reorder(int oldIndex, int newIndex) {
    final list = [...sections];
    if (oldIndex < newIndex) newIndex -= 1;
    list.insert(newIndex, list.removeAt(oldIndex));
    return copyWith(sections: list);
  }

  /// Version of the saved layout. A kind of section a later version brings (its entry in
  /// [addedIn]) is placed once into a layout saved before, after the section that precedes it
  /// in [defaultSections], so it shows up without touching the user's order; removing it
  /// later is kept.
  static const int layoutVersion = 1;

  /// The layout version that brought each kind of section (1 when absent: the first layout).
  static const Map<KitsuHomeSectionType, int> addedIn = {};

  static int versionOf(KitsuHomeSectionType type, [Map<KitsuHomeSectionType, int> added = addedIn]) =>
      added[type] ?? 1;

  Map<String, dynamic> toJson() => {
        'layout': layoutVersion,
        'sections': [for (final s in sections) s.toJson()],
        'tileSize': tileSize.name,
      };

  /// Tolerant: unknown sections are skipped, an empty or broken layout is the default one.
  factory KitsuHomePreferences.fromJson(Object? json) {
    if (json is! Map) return KitsuHomePreferences();
    final raw = json['sections'];
    final sections = raw is List
        ? [
            for (final s in raw)
              if (KitsuHomeSection.tryFromJson(s) case final parsed?) parsed,
          ]
        : <KitsuHomeSection>[];
    final version = json['layout'] is int ? json['layout'] as int : layoutVersion;
    if (sections.isNotEmpty) migrate(sections, from: version);
    return KitsuHomePreferences(
      sections: sections.isEmpty ? null : sections,
      tileSize: HomePageTileSize.values.where((t) => t.name == json['tileSize']).firstOrNull ?? HomePageTileSize.l,
    );
  }

  /// Places into [sections] (a layout saved at version [from]) the default sections of every
  /// kind brought after it ([added], [addedIn] by default) that the layout does not have yet,
  /// each after the nearest default section before it (same kind and media type) that the
  /// layout has.
  @visibleForTesting
  static void migrate(
    List<KitsuHomeSection> sections, {
    required int from,
    Map<KitsuHomeSectionType, int> added = addedIn,
    List<KitsuHomeSection> defaults = defaultSections,
  }) {
    for (var i = 0; i < defaults.length; i++) {
      final section = defaults[i];
      if (versionOf(section.type, added) <= from || sections.any((s) => s.type == section.type)) continue;
      var at = 0;
      for (var j = i - 1; j >= 0; j--) {
        final d = defaults[j];
        final before =
            sections.lastIndexWhere((s) => s.type == d.type && s.category == d.category && s.filter == d.filter);
        if (before >= 0) {
          at = before + 1;
          break;
        }
      }
      sections.insertAll(at, [
        for (final d in defaults)
          if (d.type == section.type) d,
      ]);
    }
  }

  static Future<KitsuHomePreferences> load() async {
    try {
      final text = (await SharedPreferences.getInstance()).getString(storageKey);
      if (text != null) return KitsuHomePreferences.fromJson(jsonDecode(text));
    } catch (e) {
      debugPrint('Kitsu home preferences: $e');
    }
    return KitsuHomePreferences();
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(toJson()));
  }

  @override
  bool operator ==(Object other) =>
      other is KitsuHomePreferences && other.tileSize == tileSize && listEquals(other.sections, sections);

  @override
  int get hashCode => Object.hash(tileSize, Object.hashAll(sections));
}

/// What the Kitsu home shows: the layout, and whether the saved one has been read yet.
@immutable
class KitsuHomeState {
  final KitsuHomePreferences preferences;
  final bool loaded;

  const KitsuHomeState(this.preferences, {this.loaded = false});

  @override
  bool operator ==(Object other) =>
      other is KitsuHomeState && other.loaded == loaded && other.preferences == preferences;

  @override
  int get hashCode => Object.hash(preferences, loaded);
}

/// The Kitsu home layout, shared by the home tab and the Kitsu home settings. Each change is
/// saved at once ([KitsuHomePreferences.storageKey]).
class KitsuHomePreferencesCubit extends Cubit<KitsuHomeState> {
  KitsuHomePreferencesCubit() : super(KitsuHomeState(KitsuHomePreferences()));

  static KitsuHomePreferencesCubit instance = KitsuHomePreferencesCubit();

  /// Tests: a fresh cubit that reads the saved layout again.
  @visibleForTesting
  static void resetInstance() => instance = KitsuHomePreferencesCubit();

  Future<void>? _loading;

  /// A change was made: a saved layout read after it must not replace it.
  bool _changed = false;

  /// Reads the saved layout once.
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    final saved = await KitsuHomePreferences.load();
    if (!isClosed && !_changed) emit(KitsuHomeState(saved, loaded: true));
  }

  /// Shows [preferences] and saves them.
  Future<void> update(KitsuHomePreferences preferences) async {
    _changed = true;
    _loading ??= Future<void>.value();
    emit(KitsuHomeState(preferences, loaded: true));
    try {
      await preferences.save();
    } catch (e) {
      debugPrint('Kitsu home preferences: $e');
    }
  }

  /// Back to the default layout.
  Future<void> reset() => update(KitsuHomePreferences());
}
