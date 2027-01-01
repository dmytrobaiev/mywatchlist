import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show HomePageTileSize;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Kinds of AniList home section. Saved by name: a kind a later build drops is skipped on load.
enum AnilistHomeSectionType {
  /// Today's episodes (`Page.airingSchedules` from midnight to midnight), the user's first.
  airingToday,

  /// The episodes of the user's Watching and Planning anime over the seven days from today.
  airingWeek,

  /// The user's Watching (Reading) titles with their next episode (chapter).
  upNext,

  /// AniList's trending titles.
  trending,

  /// The anime of the current season, most popular first.
  thisSeason,

  /// The anime of the next season, most popular first.
  nextSeason,

  /// AniList's best rated titles.
  topRated,

  /// AniList's most popular titles.
  popular,

  /// The most awaited titles not released yet.
  upcoming,

  /// The titles of the user's list updated last.
  recentlyUpdated,

  /// What the people the user follows did lately.
  following,

  /// The latest reviews.
  reviews,

  /// Everyone's latest recommendations.
  recommendations,

  /// The recommendations of the titles on the user's list that are not on it yet.
  forYou,

  /// The characters and staff born today.
  birthdays,

  /// The forum threads replied to last.
  forum;

  /// The media types the section can show (one: no choice in the settings).
  List<String> get categories => switch (this) {
        upNext || trending || topRated || popular || upcoming || recentlyUpdated || reviews => const [
            'anime',
            'manga',
          ],
        _ => const ['anime'],
      };

  /// Whether the settings offer a format filter ([AnilistHomeFilter]).
  bool get filtered => this == trending || this == topRated || this == popular || this == upcoming;

  /// Whether the section reads the user's AniList account (hidden when signed out).
  bool get personal =>
      this == airingWeek || this == upNext || this == recentlyUpdated || this == following || this == forYou;

  /// Whether the section is a list of rows (activities, threads) rather than a row of cards.
  bool get tiles => this == following || this == forum;

  /// Name of the kind of section in the home settings.
  String get label {
    final s = S.current;
    return switch (this) {
      airingToday => s.Alh_Type_Airing_Today,
      airingWeek => s.Alh_Type_Airing_Week,
      upNext => s.Alh_Type_Up_Next,
      trending => s.Alh_Type_Trending,
      thisSeason => s.Alh_Type_This_Season,
      nextSeason => s.Ahx_Sec_Next_Season,
      topRated => s.Alh_Type_Top,
      popular => s.Alh_Type_Popular,
      upcoming => s.Alh_Type_Upcoming,
      recentlyUpdated => s.Alh_Type_Recent,
      following => s.Ahx_Sec_Following,
      reviews => s.Alh_Type_Reviews,
      recommendations => s.Alh_Type_Recommendations,
      forYou => s.Ahx_Sec_Recommended,
      birthdays => s.Ahx_Sec_Birthdays,
      forum => s.Alh_Type_Forum,
    };
  }

  IconData get icon => switch (this) {
        airingToday => Icons.calendar_month_rounded,
        airingWeek => Icons.view_week_outlined,
        upNext => Icons.play_circle_outline_rounded,
        trending => Icons.trending_up,
        thisSeason => Icons.wb_sunny_outlined,
        nextSeason => Icons.event_outlined,
        topRated => Icons.star,
        popular => Icons.local_fire_department_outlined,
        upcoming => Icons.upcoming,
        recentlyUpdated => Icons.history_rounded,
        following => Icons.people_alt_outlined,
        reviews => Icons.rate_review_outlined,
        recommendations => Icons.thumb_up_alt_outlined,
        forYou => Icons.auto_awesome_outlined,
        birthdays => Icons.cake_outlined,
        forum => Icons.forum_outlined,
      };
}

/// The format (or country of origin) a catalogue section is narrowed to.
enum AnilistHomeFilter {
  all(null),
  tv('anime'),
  movie('anime'),
  ova('anime'),
  ona('anime'),
  special('anime'),
  manga('manga'),
  novel('manga'),
  oneShot('manga'),
  manhwa('manga'),
  manhua('manga');

  const AnilistHomeFilter(this.category);

  /// The media type the filter applies to; null for [all].
  final String? category;

  /// The filters offered for [category].
  static List<AnilistHomeFilter> of(String category) => [
        for (final f in values)
          if (f.category == null || f.category == category) f,
      ];

  /// [query] narrowed to this filter.
  AnilistMediaQuery apply(AnilistMediaQuery query) => switch (this) {
        all => query,
        tv => query.copyWith(formats: const ['TV', 'TV_SHORT']),
        movie => query.copyWith(formats: const ['MOVIE']),
        ova => query.copyWith(formats: const ['OVA']),
        ona => query.copyWith(formats: const ['ONA']),
        special => query.copyWith(formats: const ['SPECIAL']),
        manga => query.copyWith(formats: const ['MANGA'], country: 'JP'),
        novel => query.copyWith(formats: const ['NOVEL']),
        oneShot => query.copyWith(formats: const ['ONE_SHOT']),
        manhwa => query.copyWith(country: 'KR'),
        manhua => query.copyWith(country: 'CN'),
      };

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

/// Bounds of the item count of a section (the slider of the AniList home settings).
const int kAnilistHomeMinItems = 5;
const int kAnilistHomeMaxItems = 30;

/// The media type label of the home settings ("Anime", "Manga").
String anilistCategoryLabel(String category) =>
    category == 'manga' ? S.current.Hw_Genres_Manga : S.current.Hw_Genres_Anime;

/// One section of the AniList home.
@immutable
class AnilistHomeSection {
  final AnilistHomeSectionType type;

  /// `anime` or `manga` (one of [AnilistHomeSectionType.categories]).
  final String category;
  final AnilistHomeFilter filter;
  final bool enabled;
  final int itemCount;
  final String? customTitle;

  const AnilistHomeSection({
    required this.type,
    this.category = 'anime',
    this.filter = AnilistHomeFilter.all,
    this.enabled = true,
    this.itemCount = 15,
    this.customTitle,
  });

  bool get isManga => category == 'manga';

  AnilistHomeSection copyWith({
    AnilistHomeSectionType? type,
    String? category,
    AnilistHomeFilter? filter,
    bool? enabled,
    int? itemCount,
    String? Function()? customTitle,
  }) =>
      AnilistHomeSection(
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
        if (filter != AnilistHomeFilter.all) 'filter': filter.name,
        'enabled': enabled,
        'itemCount': itemCount,
        if (customTitle != null) 'customTitle': customTitle,
      };

  /// Null for a kind of section this build does not know. A media type the kind does not offer
  /// becomes its first one; a filter of another media type (or unknown) becomes "all".
  static AnilistHomeSection? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final type = AnilistHomeSectionType.values.where((t) => t.name == json['type']).firstOrNull;
    if (type == null) return null;
    final saved = json['category'];
    final category = saved is String && type.categories.contains(saved) ? saved : type.categories.first;
    final filter = AnilistHomeFilter.values.where((f) => f.name == json['filter']).firstOrNull;
    final title = json['customTitle'];
    return AnilistHomeSection(
      type: type,
      category: category,
      filter: type.filtered && filter != null && (filter.category == null || filter.category == category)
          ? filter
          : AnilistHomeFilter.all,
      enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
      itemCount: ((json['itemCount'] as num?)?.toInt() ?? 15).clamp(kAnilistHomeMinItems, kAnilistHomeMaxItems),
      customTitle: title is String && title.trim().isNotEmpty ? title : null,
    );
  }

  /// The title of the section in the app language (read at each build); [now] places the
  /// seasons.
  String defaultTitle({DateTime? now}) {
    final s = S.current;
    final manga = isManga;
    final base = switch (type) {
      AnilistHomeSectionType.airingToday => s.Alh_Type_Airing_Today,
      AnilistHomeSectionType.airingWeek => s.Alh_Type_Airing_Week,
      AnilistHomeSectionType.upNext => manga ? s.Alh_Up_Next_Manga : s.Alh_Up_Next_Anime,
      AnilistHomeSectionType.trending => manga ? s.Alh_Trending_Manga : s.Alh_Trending_Anime,
      AnilistHomeSectionType.thisSeason || AnilistHomeSectionType.nextSeason => _seasonTitle(now ?? DateTime.now()),
      AnilistHomeSectionType.topRated => manga ? s.Alh_Top_Manga : s.Alh_Top_Anime,
      AnilistHomeSectionType.popular => manga ? s.Alh_Popular_Manga : s.Alh_Popular_Anime,
      AnilistHomeSectionType.upcoming => manga ? s.Alh_Upcoming_Manga : s.Alh_Upcoming_Anime,
      AnilistHomeSectionType.recentlyUpdated => manga ? s.Alh_Recent_Manga : s.Alh_Recent_Anime,
      AnilistHomeSectionType.following => s.Ahx_Sec_Following,
      AnilistHomeSectionType.reviews => manga ? s.Alh_Reviews_Manga : s.Alh_Reviews_Anime,
      AnilistHomeSectionType.recommendations => s.Alh_Type_Recommendations,
      AnilistHomeSectionType.forYou => s.Ahx_Sec_Recommended,
      AnilistHomeSectionType.birthdays => s.Ahx_Sec_Birthdays,
      AnilistHomeSectionType.forum => s.Alh_Forum_Recent,
    };
    return filter == AnilistHomeFilter.all ? base : s.Alh_With_Filter(base, filter.label);
  }

  /// The season ([AnilistHomeSectionType.thisSeason] or the next one) as `(SEASON, year)`.
  (String, int) season(DateTime now) {
    final current = AnilistDiscoverService.seasonOf(now);
    return type == AnilistHomeSectionType.nextSeason
        ? AnilistFeedsService.nextSeason(current.$1, current.$2)
        : current;
  }

  String _seasonTitle(DateTime now) {
    final (name, year) = season(now);
    return S.current.Ahx_Season_Title(AnilistLabels.season(name), '$year');
  }

  String displayTitle({DateTime? now}) {
    final custom = customTitle;
    return custom != null && custom.isNotEmpty ? custom : defaultTitle(now: now);
  }

  @override
  bool operator ==(Object other) =>
      other is AnilistHomeSection &&
      other.type == type &&
      other.category == category &&
      other.filter == filter &&
      other.enabled == enabled &&
      other.itemCount == itemCount &&
      other.customTitle == customTitle;

  @override
  int get hashCode => Object.hash(type, category, filter, enabled, itemCount, customTitle);

  @override
  String toString() => 'AnilistHomeSection(${type.name}, $category, ${filter.name}, $enabled, $itemCount)';
}

/// The layout of the AniList home: its sections in order and the size of the cards. AniList's
/// own setting, saved under [storageKey]: MyAnimeList's home layout is never read.
@immutable
class AnilistHomePreferences {
  final List<AnilistHomeSection> sections;
  final HomePageTileSize tileSize;

  AnilistHomePreferences({List<AnilistHomeSection>? sections, this.tileSize = HomePageTileSize.l})
      : sections = List.unmodifiable(sections ?? defaultSections);

  static const String storageKey = 'anilist_home_preferences';

  /// The default home, in MyAnimeList's order: the schedule and the user's rows first, then
  /// the seasons and AniList's charts, the community (following, reviews, recommendations),
  /// the birthdays and the forum.
  static const List<AnilistHomeSection> defaultSections = [
    AnilistHomeSection(type: AnilistHomeSectionType.airingToday),
    AnilistHomeSection(type: AnilistHomeSectionType.airingWeek),
    AnilistHomeSection(type: AnilistHomeSectionType.upNext),
    AnilistHomeSection(type: AnilistHomeSectionType.trending),
    AnilistHomeSection(type: AnilistHomeSectionType.thisSeason),
    AnilistHomeSection(type: AnilistHomeSectionType.forYou),
    AnilistHomeSection(type: AnilistHomeSectionType.following, itemCount: 5),
    AnilistHomeSection(type: AnilistHomeSectionType.nextSeason),
    AnilistHomeSection(type: AnilistHomeSectionType.upNext, category: 'manga'),
    AnilistHomeSection(type: AnilistHomeSectionType.trending, category: 'manga'),
    AnilistHomeSection(type: AnilistHomeSectionType.topRated),
    AnilistHomeSection(type: AnilistHomeSectionType.popular),
    AnilistHomeSection(type: AnilistHomeSectionType.upcoming),
    AnilistHomeSection(type: AnilistHomeSectionType.recentlyUpdated, enabled: false),
    AnilistHomeSection(type: AnilistHomeSectionType.reviews, itemCount: 10),
    AnilistHomeSection(type: AnilistHomeSectionType.recommendations, itemCount: 10),
    AnilistHomeSection(type: AnilistHomeSectionType.birthdays),
    AnilistHomeSection(type: AnilistHomeSectionType.forum, itemCount: 5),
  ];

  List<AnilistHomeSection> get enabledSections => [
        for (final s in sections)
          if (s.enabled) s,
      ];

  AnilistHomePreferences copyWith({List<AnilistHomeSection>? sections, HomePageTileSize? tileSize}) =>
      AnilistHomePreferences(sections: sections ?? this.sections, tileSize: tileSize ?? this.tileSize);

  /// The layout with the section at [oldIndex] moved to [newIndex] (the index of
  /// [ReorderableListView.onReorder], counted before the removal).
  AnilistHomePreferences reorder(int oldIndex, int newIndex) {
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
  static const Map<AnilistHomeSectionType, int> addedIn = {};

  static int versionOf(AnilistHomeSectionType type) => addedIn[type] ?? 1;

  Map<String, dynamic> toJson() => {
        'layout': layoutVersion,
        'sections': [for (final s in sections) s.toJson()],
        'tileSize': tileSize.name,
      };

  /// Tolerant: unknown sections are skipped, an empty or broken layout is the default one.
  factory AnilistHomePreferences.fromJson(Object? json) {
    if (json is! Map) return AnilistHomePreferences();
    final raw = json['sections'];
    final sections = raw is List
        ? [
            for (final s in raw)
              if (AnilistHomeSection.tryFromJson(s) case final parsed?) parsed,
          ]
        : <AnilistHomeSection>[];
    final version = json['layout'] is int ? json['layout'] as int : layoutVersion;
    if (sections.isNotEmpty) migrate(sections, from: version);
    return AnilistHomePreferences(
      sections: sections.isEmpty ? null : sections,
      tileSize: HomePageTileSize.values.where((t) => t.name == json['tileSize']).firstOrNull ?? HomePageTileSize.l,
    );
  }

  /// Places into [sections] (a layout saved at version [from]) the default sections of every
  /// kind brought after it that the layout does not have yet, each after the nearest default
  /// section before it (same kind and media type) that the layout has.
  @visibleForTesting
  static void migrate(List<AnilistHomeSection> sections, {required int from}) {
    for (var i = 0; i < defaultSections.length; i++) {
      final section = defaultSections[i];
      if (versionOf(section.type) <= from || sections.any((s) => s.type == section.type)) continue;
      var at = 0;
      for (var j = i - 1; j >= 0; j--) {
        final d = defaultSections[j];
        final before =
            sections.lastIndexWhere((s) => s.type == d.type && s.category == d.category && s.filter == d.filter);
        if (before >= 0) {
          at = before + 1;
          break;
        }
      }
      // Every default section of this new kind, in their default order.
      final added = [
        for (final d in defaultSections)
          if (d.type == section.type) d,
      ];
      sections.insertAll(at, added);
    }
  }

  static Future<AnilistHomePreferences> load() async {
    try {
      final text = (await SharedPreferences.getInstance()).getString(storageKey);
      if (text != null) return AnilistHomePreferences.fromJson(jsonDecode(text));
    } catch (e) {
      debugPrint('AniList home preferences: $e');
    }
    return AnilistHomePreferences();
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(toJson()));
  }

  @override
  bool operator ==(Object other) =>
      other is AnilistHomePreferences && other.tileSize == tileSize && listEquals(other.sections, sections);

  @override
  int get hashCode => Object.hash(tileSize, Object.hashAll(sections));
}
