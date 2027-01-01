import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show HomePageTileSize;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_feeds.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Kinds of Simkl home section. Saved by name: a kind a later build drops is skipped on load.
enum SimklHomeSectionType {
  /// Today's episodes (movies: today's releases) from Simkl's calendar, the user's titles first.
  airing,

  /// The week's episodes of the user's Watching and Plan to watch titles, Monday to Sunday,
  /// from Simkl's calendar (MyAnimeList's "Airing this week").
  week,

  /// The user's paused sessions and the next episode of every title being watched.
  continueWatching,

  /// The user's "Plan to watch" titles, latest first.
  planned,

  /// Simkl's trending chart of the day.
  trending,

  /// Simkl's new premieres.
  premieres,

  /// Simkl's upcoming premieres.
  soon,

  /// Simkl's best rated titles.
  best,

  /// One TMDB list ([SimklHomeSection.tmdbFeed]): movies, shows or people, from the metadata API.
  tmdb;

  /// The catalogues the section can show: Simkl has no premieres, upcoming or best list for
  /// movies, and movies have no next episode; "All" mixes the user's lists or the calendars.
  List<SimklHomeKind> get kinds => switch (this) {
        airing || planned => SimklHomeKind.values,
        week => const [SimklHomeKind.all, SimklHomeKind.tv, SimklHomeKind.anime],
        continueWatching => const [SimklHomeKind.all, SimklHomeKind.tv, SimklHomeKind.anime],
        trending => const [SimklHomeKind.tv, SimklHomeKind.anime, SimklHomeKind.movie],
        premieres || soon || best => const [SimklHomeKind.tv, SimklHomeKind.anime],
        // The list decides what it holds.
        tmdb => const [SimklHomeKind.all],
      };

  /// Whether the section reads the user's Simkl lists (hidden when signed out).
  bool get personal => this == continueWatching || this == planned;

  /// Name of the kind of section in the home settings.
  String get label => switch (this) {
        airing => S.current.Sk_Feed_Airing,
        week => S.current.Upv2_Airing_This_Week,
        continueWatching => S.current.Sk_Continue_Watching,
        planned => S.current.Smp_Plan_To_Watch,
        trending => S.current.Sk_Feed_Trending,
        premieres => S.current.Sk_Feed_Premieres,
        soon => S.current.Scf_Feed_Soon,
        best => S.current.Skh_Type_Best,
        tmdb => S.current.Sht_Type_Tmdb,
      };

  IconData get icon => switch (this) {
        airing => Icons.calendar_month_rounded,
        week => Icons.view_week_outlined,
        continueWatching => Icons.play_circle_outline_rounded,
        planned => Icons.bookmark_border_rounded,
        trending => Icons.trending_up,
        premieres => Icons.fiber_new_outlined,
        soon => Icons.upcoming,
        best => Icons.star,
        tmdb => Icons.local_movies_outlined,
      };
}

/// The TMDB lists a home section can show, grouped as the section settings offer them.
enum SimklTmdbFeedGroup {
  movies([
    SimklTmdbFeed.popularMovie,
    SimklTmdbFeed.topRatedMovie,
    SimklTmdbFeed.nowPlayingMovie,
    SimklTmdbFeed.upcomingMovie,
    SimklTmdbFeed.trendingMovieDay,
    SimklTmdbFeed.trendingMovieWeek,
  ]),
  shows([
    SimklTmdbFeed.popularTv,
    SimklTmdbFeed.topRatedTv,
    SimklTmdbFeed.onTheAirTv,
    SimklTmdbFeed.airingTodayTv,
    SimklTmdbFeed.trendingTvDay,
    SimklTmdbFeed.trendingTvWeek,
  ]),
  people([
    SimklTmdbFeed.trendingPersonWeek,
    SimklTmdbFeed.trendingPersonDay,
    SimklTmdbFeed.popularPerson,
  ]),
  trending([SimklTmdbFeed.trendingAllDay, SimklTmdbFeed.trendingAllWeek]);

  const SimklTmdbFeedGroup(this.feeds);

  final List<SimklTmdbFeed> feeds;

  String get label => switch (this) {
        movies => S.current.Skm_Movies,
        shows => S.current.Skm_Shows,
        people => S.current.Sht_Group_People,
        trending => S.current.Sk_Feed_Trending,
      };
}

/// Names and icons of the TMDB lists on the Simkl home.
extension SimklTmdbFeedLabel on SimklTmdbFeed {
  /// The name of the list in the app language (read at each build).
  String get label {
    final s = S.current;
    return switch (this) {
      SimklTmdbFeed.trendingAllDay => s.Sht_Trending_All_Day,
      SimklTmdbFeed.trendingAllWeek => s.Sht_Trending_All_Week,
      SimklTmdbFeed.trendingMovieDay => s.Sht_Trending_Movie_Day,
      SimklTmdbFeed.trendingMovieWeek => s.Sht_Trending_Movie_Week,
      SimklTmdbFeed.trendingTvDay => s.Sht_Trending_Tv_Day,
      SimklTmdbFeed.trendingTvWeek => s.Sht_Trending_Tv_Week,
      SimklTmdbFeed.trendingPersonDay => s.Sht_Trending_Person_Day,
      SimklTmdbFeed.trendingPersonWeek => s.Sht_Trending_Person_Week,
      SimklTmdbFeed.popularMovie => s.Sht_Popular_Movie,
      SimklTmdbFeed.popularTv => s.Sht_Popular_Tv,
      SimklTmdbFeed.popularPerson => s.Sht_Popular_Person,
      SimklTmdbFeed.topRatedMovie => s.Sht_Top_Rated_Movie,
      SimklTmdbFeed.topRatedTv => s.Sht_Top_Rated_Tv,
      SimklTmdbFeed.nowPlayingMovie => s.Sht_Now_Playing_Movie,
      SimklTmdbFeed.upcomingMovie => s.Sht_Upcoming_Movie,
      SimklTmdbFeed.onTheAirTv => s.Sht_On_The_Air_Tv,
      SimklTmdbFeed.airingTodayTv => s.Sht_Airing_Today_Tv,
    };
  }

  IconData get icon => switch (type) {
        SimklTmdbItemType.movie => Icons.movie_outlined,
        SimklTmdbItemType.tv => Icons.tv_rounded,
        SimklTmdbItemType.person => Icons.person_outline_rounded,
        null => Icons.trending_up,
      };
}

/// The catalogue of a Simkl home section: one of Simkl's three, or all of them.
enum SimklHomeKind {
  all,
  tv,
  anime,
  movie;

  /// The Simkl catalogues the section reads.
  List<SimklKind> get catalogues => switch (this) {
        all => const [SimklKind.tv, SimklKind.anime, SimklKind.movie],
        tv => const [SimklKind.tv],
        anime => const [SimklKind.anime],
        movie => const [SimklKind.movie],
      };

  /// The one catalogue, null for [all].
  SimklKind? get single => switch (this) {
        all => null,
        tv => SimklKind.tv,
        anime => SimklKind.anime,
        movie => SimklKind.movie,
      };

  String get label => switch (this) {
        all => S.current.Skh_Kind_All,
        tv => S.current.Skm_Shows,
        anime => S.current.UserList_Anime,
        movie => S.current.Skm_Movies,
      };
}

/// Bounds of the item count of a section (the slider of the Simkl home settings).
const int kSimklHomeMinItems = 5;
const int kSimklHomeMaxItems = 30;

/// One section of the Simkl home.
@immutable
class SimklHomeSection {
  final SimklHomeSectionType type;
  final SimklHomeKind kind;
  final bool enabled;
  final int itemCount;
  final String? customTitle;

  /// The list of a [SimklHomeSectionType.tmdb] section (null for the others).
  final SimklTmdbFeed? tmdbFeed;

  const SimklHomeSection({
    required this.type,
    required this.kind,
    this.enabled = true,
    this.itemCount = 15,
    this.customTitle,
    this.tmdbFeed,
  });

  /// A section showing the TMDB list [feed].
  const SimklHomeSection.tmdb(
    SimklTmdbFeed feed, {
    this.enabled = true,
    this.itemCount = 15,
    this.customTitle,
  })  : type = SimklHomeSectionType.tmdb,
        kind = SimklHomeKind.all,
        tmdbFeed = feed;

  /// The list a TMDB section shows (popular movies when none was saved).
  SimklTmdbFeed get feed => tmdbFeed ?? SimklTmdbFeed.popularMovie;

  SimklHomeSection copyWith({
    SimklHomeSectionType? type,
    SimklHomeKind? kind,
    bool? enabled,
    int? itemCount,
    String? Function()? customTitle,
    SimklTmdbFeed? tmdbFeed,
  }) =>
      SimklHomeSection(
        type: type ?? this.type,
        kind: kind ?? this.kind,
        enabled: enabled ?? this.enabled,
        itemCount: itemCount ?? this.itemCount,
        customTitle: customTitle == null ? this.customTitle : customTitle(),
        tmdbFeed: tmdbFeed ?? this.tmdbFeed,
      );

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'kind': kind.name,
        'enabled': enabled,
        'itemCount': itemCount,
        if (customTitle != null) 'customTitle': customTitle,
        if (type == SimklHomeSectionType.tmdb) 'tmdbFeed': feed.api,
      };

  /// Null for a kind of section (or a TMDB list) this build does not know. A catalogue the kind
  /// does not offer becomes its first one.
  static SimklHomeSection? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final type = SimklHomeSectionType.values.where((t) => t.name == json['type']).firstOrNull;
    if (type == null) return null;
    final saved = SimklHomeKind.values.where((k) => k.name == json['kind']).firstOrNull;
    final kind = saved != null && type.kinds.contains(saved) ? saved : type.kinds.first;
    final title = json['customTitle'];
    SimklTmdbFeed? feed;
    if (type == SimklHomeSectionType.tmdb) {
      feed = SimklTmdbFeed.byApi(json['tmdbFeed'] as String?);
      if (feed == null) return null;
    }
    return SimklHomeSection(
      type: type,
      kind: kind,
      enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
      itemCount: ((json['itemCount'] as num?)?.toInt() ?? 15).clamp(kSimklHomeMinItems, kSimklHomeMaxItems),
      customTitle: title is String && title.trim().isNotEmpty ? title : null,
      tmdbFeed: feed,
    );
  }

  /// The title of the section in the app language (read at each build).
  String get defaultTitle {
    final s = S.current;
    return switch ((type, kind)) {
      (SimklHomeSectionType.airing, SimklHomeKind.all) => s.Sk_Feed_Airing,
      (SimklHomeSectionType.airing, SimklHomeKind.tv) => s.Skh_Airing_Tv,
      (SimklHomeSectionType.airing, SimklHomeKind.anime) => s.Skh_Airing_Anime,
      (SimklHomeSectionType.airing, SimklHomeKind.movie) => s.Skm_Feed_Releases_Today,
      (SimklHomeSectionType.week, SimklHomeKind.all) => s.Upv2_Airing_This_Week,
      (SimklHomeSectionType.week, _) => s.Skh_With_Kind(s.Upv2_Airing_This_Week, kind.label),
      (SimklHomeSectionType.continueWatching, SimklHomeKind.all) => s.Skr_Up_Next,
      (SimklHomeSectionType.continueWatching, _) => s.Skh_With_Kind(s.Skr_Up_Next, kind.label),
      (SimklHomeSectionType.planned, SimklHomeKind.all) => s.Smp_Plan_To_Watch,
      (SimklHomeSectionType.planned, SimklHomeKind.tv) => s.Skh_Planned_Tv,
      (SimklHomeSectionType.planned, SimklHomeKind.anime) => s.Skh_Planned_Anime,
      (SimklHomeSectionType.planned, SimklHomeKind.movie) => s.Skh_Planned_Movies,
      (SimklHomeSectionType.trending, SimklHomeKind.tv) => s.Skh_Trending_Tv,
      (SimklHomeSectionType.trending, SimklHomeKind.movie) => s.Skh_Trending_Movies,
      (SimklHomeSectionType.trending, _) => s.Skh_Trending_Anime,
      (SimklHomeSectionType.premieres, SimklHomeKind.tv) => s.Skh_Premieres_Tv,
      (SimklHomeSectionType.premieres, _) => s.Skh_Premieres_Anime,
      (SimklHomeSectionType.soon, SimklHomeKind.tv) => s.Skh_Soon_Tv,
      (SimklHomeSectionType.soon, _) => s.Skh_Soon_Anime,
      (SimklHomeSectionType.best, SimklHomeKind.tv) => s.Skh_Best_Tv,
      (SimklHomeSectionType.best, _) => s.Scf_Feed_Best,
      (SimklHomeSectionType.tmdb, _) => feed.label,
    };
  }

  String get displayTitle {
    final custom = customTitle;
    return custom != null && custom.isNotEmpty ? custom : defaultTitle;
  }

  @override
  bool operator ==(Object other) =>
      other is SimklHomeSection &&
      other.type == type &&
      other.kind == kind &&
      other.enabled == enabled &&
      other.itemCount == itemCount &&
      other.customTitle == customTitle &&
      other.tmdbFeed == tmdbFeed;

  @override
  int get hashCode => Object.hash(type, kind, enabled, itemCount, customTitle, tmdbFeed);

  @override
  String toString() => 'SimklHomeSection(${type.name}, ${tmdbFeed?.api ?? kind.name}, $enabled, $itemCount)';
}

/// The layout of the Simkl home: its sections in order and the size of the cards. Simkl's own
/// setting, saved under [storageKey]: MyAnimeList's home layout is never read.
@immutable
class SimklHomePreferences {
  final List<SimklHomeSection> sections;
  final HomePageTileSize tileSize;

  SimklHomePreferences({List<SimklHomeSection>? sections, this.tileSize = HomePageTileSize.l})
      : sections = List.unmodifiable(sections ?? defaultSections);

  static const String storageKey = 'simkl_home_preferences';

  /// The default home, in MyAnimeList's order: the schedule and the user's rows first, then the
  /// charts of the three catalogues, the premieres, what comes next and the best titles, then
  /// TMDB's trending people and popular movies. Added at the end: a saved layout is never
  /// reordered (it keeps its own sections).
  static const List<SimklHomeSection> defaultSections = [
    SimklHomeSection(type: SimklHomeSectionType.airing, kind: SimklHomeKind.all),
    SimklHomeSection(type: SimklHomeSectionType.week, kind: SimklHomeKind.all),
    SimklHomeSection(type: SimklHomeSectionType.continueWatching, kind: SimklHomeKind.all),
    SimklHomeSection(type: SimklHomeSectionType.planned, kind: SimklHomeKind.movie),
    SimklHomeSection(type: SimklHomeSectionType.trending, kind: SimklHomeKind.tv),
    SimklHomeSection(type: SimklHomeSectionType.trending, kind: SimklHomeKind.anime),
    SimklHomeSection(type: SimklHomeSectionType.trending, kind: SimklHomeKind.movie),
    SimklHomeSection(type: SimklHomeSectionType.premieres, kind: SimklHomeKind.tv),
    SimklHomeSection(type: SimklHomeSectionType.premieres, kind: SimklHomeKind.anime),
    SimklHomeSection(type: SimklHomeSectionType.soon, kind: SimklHomeKind.tv),
    SimklHomeSection(type: SimklHomeSectionType.soon, kind: SimklHomeKind.anime),
    SimklHomeSection(type: SimklHomeSectionType.best, kind: SimklHomeKind.tv),
    SimklHomeSection(type: SimklHomeSectionType.best, kind: SimklHomeKind.anime),
    SimklHomeSection.tmdb(SimklTmdbFeed.trendingPersonWeek),
    SimklHomeSection.tmdb(SimklTmdbFeed.popularMovie),
  ];

  List<SimklHomeSection> get enabledSections => [
        for (final s in sections)
          if (s.enabled) s,
      ];

  SimklHomePreferences copyWith({List<SimklHomeSection>? sections, HomePageTileSize? tileSize}) =>
      SimklHomePreferences(sections: sections ?? this.sections, tileSize: tileSize ?? this.tileSize);

  /// The layout with the section at [oldIndex] moved to [newIndex] (the index of
  /// [ReorderableListView.onReorder], counted before the removal).
  SimklHomePreferences reorder(int oldIndex, int newIndex) {
    final list = [...sections];
    if (oldIndex < newIndex) newIndex -= 1;
    list.insert(newIndex, list.removeAt(oldIndex));
    return copyWith(sections: list);
  }

  /// Version of the saved layout: 2 brought the TMDB lists, 3 "Airing this week". A layout saved before (version 1)
  /// gets the default TMDB sections appended once, at the end, so the new sections show up
  /// without touching the user's order; removing them later is kept.
  static const int layoutVersion = 3;

  Map<String, dynamic> toJson() => {
        'layout': layoutVersion,
        'sections': [for (final s in sections) s.toJson()],
        'tileSize': tileSize.name,
      };

  /// Tolerant: unknown sections are skipped, an empty or broken layout is the default one.
  factory SimklHomePreferences.fromJson(Object? json) {
    if (json is! Map) return SimklHomePreferences();
    final raw = json['sections'];
    final sections = raw is List
        ? [
            for (final s in raw)
              if (SimklHomeSection.tryFromJson(s) case final parsed?) parsed,
          ]
        : const <SimklHomeSection>[];
    final version = json['layout'] is int ? json['layout'] as int : 1;
    if (version < 2 && sections.isNotEmpty && sections.every((s) => s.type != SimklHomeSectionType.tmdb)) {
      sections.addAll(defaultSections.where((s) => s.type == SimklHomeSectionType.tmdb));
    }
    // Version 3 brought "Airing this week": placed once after the first "Airing today".
    if (version < 3 && sections.isNotEmpty && sections.every((s) => s.type != SimklHomeSectionType.week)) {
      final at = sections.indexWhere((s) => s.type == SimklHomeSectionType.airing);
      sections.insert(at + 1, const SimklHomeSection(type: SimklHomeSectionType.week, kind: SimklHomeKind.all));
    }
    return SimklHomePreferences(
      sections: sections.isEmpty ? null : sections,
      tileSize: HomePageTileSize.values.where((t) => t.name == json['tileSize']).firstOrNull ?? HomePageTileSize.l,
    );
  }

  static Future<SimklHomePreferences> load() async {
    try {
      final text = (await SharedPreferences.getInstance()).getString(storageKey);
      if (text != null) return SimklHomePreferences.fromJson(jsonDecode(text));
    } catch (e) {
      debugPrint('Simkl home preferences: $e');
    }
    return SimklHomePreferences();
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(toJson()));
  }

  @override
  bool operator ==(Object other) =>
      other is SimklHomePreferences && other.tileSize == tileSize && listEquals(other.sections, sections);

  @override
  int get hashCode => Object.hash(tileSize, Object.hashAll(sections));
}
