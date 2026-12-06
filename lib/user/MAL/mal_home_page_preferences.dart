import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' hide myAnimeStatusMap;
import 'package:mywatchlist/enums.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/seasonal/season_utils.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/user/preferences/tracker_scope.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';



/// Kinds of home section. New kinds are only ever appended: the saved JSON stores the index.
enum SectionType {
  news,
  seasonNow,
  suggested,
  upcoming,
  topScore,
  topFavorites,
  topPopular,
  topAnimeAiring,
  topAnimeTV,
  topAnimeMovie,
  topAnimeSpecial,
  topManga,
  topMangaPopular,
  features,
  userList,
  forum,
  topAnimeOva,
  topAnimeOna,
  topMangaOnly,
  topOneshots,
  topDoujin,
  topLightNovels,
  topNovels,
  topManhwa,
  topManhua,
  topMangaFavorites,
  friendsActivity,
}

/// Bounds of the per-section item count (the slider of the home settings). MAL's ranking,
/// seasonal and suggestion endpoints all accept that many in one call.
const int kHomeRowMinItems = 5;
const int kHomeRowMaxItems = 30;

/// The order of the kinds in the "section type" picker: anime rows, then manga rows, then the
/// others (the enum order is the storage order and cannot be regrouped).
const List<SectionType> kSectionPickerOrder = [
  SectionType.seasonNow,
  SectionType.suggested,
  SectionType.upcoming,
  SectionType.topScore,
  SectionType.topAnimeAiring,
  SectionType.topPopular,
  SectionType.topFavorites,
  SectionType.topAnimeTV,
  SectionType.topAnimeMovie,
  SectionType.topAnimeOva,
  SectionType.topAnimeOna,
  SectionType.topAnimeSpecial,
  SectionType.topManga,
  SectionType.topMangaOnly,
  SectionType.topMangaPopular,
  SectionType.topMangaFavorites,
  SectionType.topManhwa,
  SectionType.topManhua,
  SectionType.topLightNovels,
  SectionType.topNovels,
  SectionType.topOneshots,
  SectionType.topDoujin,
  SectionType.userList,
  SectionType.friendsActivity,
  SectionType.forum,
  SectionType.news,
  SectionType.features,
];

/// The [SectionType]s that [tracker]'s home screen can populate, in picker order
/// ([kSectionPickerOrder]).
///
/// Falls back to MyAnimeList when [tracker] is [AccountType.none].
List<SectionType> supportedHomeSectionsFor(AccountType tracker) {
  switch (tracker) {
    case AccountType.myanimelist:
    case AccountType.none:
      return kSectionPickerOrder;
    case AccountType.anilist:
      return const [
        SectionType.seasonNow,
        SectionType.suggested,
        SectionType.upcoming,
        SectionType.topScore,
        SectionType.topAnimeAiring,
        SectionType.topPopular,
        SectionType.topFavorites,
        SectionType.topAnimeTV,
        SectionType.topAnimeMovie,
        SectionType.topAnimeOva,
        SectionType.topAnimeOna,
        SectionType.topAnimeSpecial,
        SectionType.topManga,
        SectionType.topMangaOnly,
        SectionType.topMangaPopular,
        SectionType.topMangaFavorites,
        SectionType.topManhwa,
        SectionType.topManhua,
        SectionType.topLightNovels,
        SectionType.topNovels,
        SectionType.topOneshots,
        SectionType.userList,
        SectionType.forum,
      ];
    case AccountType.kitsu:
      return const [
        SectionType.seasonNow,
        SectionType.upcoming,
        SectionType.topScore,
        SectionType.topAnimeAiring,
        SectionType.topPopular,
        SectionType.topFavorites,
        SectionType.topAnimeTV,
        SectionType.topAnimeMovie,
        SectionType.topAnimeOva,
        SectionType.topAnimeOna,
        SectionType.topAnimeSpecial,
        SectionType.topManga,
        SectionType.topMangaOnly,
        SectionType.topMangaPopular,
        SectionType.topMangaFavorites,
        SectionType.topManhwa,
        SectionType.topManhua,
        SectionType.topLightNovels,
        SectionType.topNovels,
        SectionType.topOneshots,
        SectionType.topDoujin,
        SectionType.userList,
        SectionType.news,
      ];
    case AccountType.simkl:
      return const [
        SectionType.seasonNow,
        SectionType.suggested,
        SectionType.upcoming,
        SectionType.topScore,
        SectionType.topAnimeAiring,
        SectionType.topPopular,
        SectionType.topFavorites,
        SectionType.topAnimeTV,
        SectionType.topAnimeMovie,
        SectionType.topAnimeSpecial,
        SectionType.userList,
      ];
  }
}

/// Whether [tracker]'s home screen can populate [type].
bool isHomeSectionSupported(AccountType tracker, SectionType type) =>
    supportedHomeSectionsFor(tracker).contains(type);

extension SectionTypeRanking on SectionType {
  /// The MAL anime ranking behind the row, null when it is not an anime ranking.
  RankingType? get animeRanking => switch (this) {
        SectionType.upcoming => RankingType.UPCOMING,
        SectionType.topScore => RankingType.ALL,
        SectionType.topFavorites => RankingType.FAVOURITE,
        SectionType.topPopular => RankingType.BYPOPULARITY,
        SectionType.topAnimeAiring => RankingType.AIRING,
        SectionType.topAnimeTV => RankingType.TV,
        SectionType.topAnimeMovie => RankingType.MOVIE,
        SectionType.topAnimeSpecial => RankingType.SPECIAL,
        SectionType.topAnimeOva => RankingType.OVA,
        SectionType.topAnimeOna => RankingType.ONA,
        _ => null,
      };

  /// The MAL manga ranking behind the row, null when it is not a manga ranking.
  MangaRanking? get mangaRanking => switch (this) {
        SectionType.topManga => MangaRanking.all,
        SectionType.topMangaPopular => MangaRanking.bypopularity,
        SectionType.topMangaOnly => MangaRanking.manga,
        SectionType.topOneshots => MangaRanking.oneshots,
        SectionType.topDoujin => MangaRanking.doujin,
        SectionType.topLightNovels => MangaRanking.lightnovels,
        SectionType.topNovels => MangaRanking.novels,
        SectionType.topManhwa => MangaRanking.manhwa,
        SectionType.topManhua => MangaRanking.manhua,
        SectionType.topMangaFavorites => MangaRanking.favorite,
        _ => null,
      };

  /// A row of anime or manga cards filled by the shared home requests (RequestsBloc).
  bool get isContentRow =>
      this == SectionType.seasonNow ||
      this == SectionType.suggested ||
      animeRanking != null ||
      mangaRanking != null;
}

class HomeSectionPreference {
  SectionType type;
  bool enabled;
  int itemCount;
  String? customTitle;
  int cacheDurationHours;

  /// [SectionType.userList]: `anime` or `manga`.
  String userCategory;

  /// [SectionType.userList]: the MAL status key (`watching`, `completed`…), null for all.
  String? userStatus;

  /// [SectionType.forum]: board and sub-board ids (MAL), null for the recent topics of the forum.
  int? boardId;
  int? subboardId;

  /// [SectionType.seasonNow]: a fixed season, null for the current one.
  SeasonType? season;
  int? year;

  HomeSectionPreference({
    required this.type,
    this.enabled = true,
    this.itemCount = 15,
    this.customTitle,
    this.cacheDurationHours = 2,
    this.userCategory = 'anime',
    this.userStatus,
    this.boardId,
    this.subboardId,
    this.season,
    this.year,
  });

  HomeSectionPreference copy() => HomeSectionPreference(
        type: type,
        enabled: enabled,
        itemCount: itemCount,
        customTitle: customTitle,
        cacheDurationHours: cacheDurationHours,
        userCategory: userCategory,
        userStatus: userStatus,
        boardId: boardId,
        subboardId: subboardId,
        season: season,
        year: year,
      );

  // Convert to JSON for storage
  Map<String, dynamic> toJson() {
    return {
      'type': type.index,
      'enabled': enabled,
      'itemCount': itemCount,
      'customTitle': customTitle,
      'cacheDurationHours': cacheDurationHours,
      'userCategory': userCategory,
      'userStatus': userStatus,
      'boardId': boardId,
      'subboardId': subboardId,
      'season': season?.name,
      'year': year,
    };
  }

  // Create from JSON when loading (tolerant: a missing or odd field takes its default)
  static HomeSectionPreference? tryFromJson(Map<String, dynamic> json) {
    final typeIndex = json['type'];
    if (typeIndex is! int || typeIndex < 0 || typeIndex >= SectionType.values.length) {
      return null;
    }
    final seasonName = json['season'];
    return HomeSectionPreference(
      type: SectionType.values[typeIndex],
      enabled: json['enabled'] as bool? ?? true,
      itemCount: ((json['itemCount'] as num?)?.toInt() ?? 15)
          .clamp(kHomeRowMinItems, kHomeRowMaxItems),
      customTitle: json['customTitle'] as String?,
      cacheDurationHours: json['cacheDurationHours'] as int? ?? 2,
      userCategory: json['userCategory'] == 'manga' ? 'manga' : 'anime',
      userStatus: json['userStatus'] as String?,
      boardId: json['boardId'] as int?,
      subboardId: json['subboardId'] as int?,
      season: SeasonType.values.where((s) => s.name == seasonName).firstOrNull,
      year: json['year'] as int?,
    );
  }

  /// The season a [SectionType.seasonNow] section shows.
  SeasonType get effectiveSeason => season ?? MalApi.getSeasonType();
  int get effectiveYear => year ?? MalApi.getCurrentSeasonYear();

  /// The title of the section in the app language (read at each build, so a language change
  /// applies at once).
  String getDefaultTitle() {
    final s = S.current;
    switch (type) {
      case SectionType.news:
        return s.Hw_Sec_News;
      case SectionType.seasonNow:
        return s.Hw_Sec_Season(seasonLabel(effectiveSeason), '$effectiveYear');
      case SectionType.suggested:
        return s.Hw_Sec_Suggested;
      case SectionType.upcoming:
        return s.Hw_Sec_Upcoming;
      case SectionType.topScore:
        return s.Hw_Sec_Top_Score;
      case SectionType.topFavorites:
        return s.Hw_Sec_Favorites;
      case SectionType.topPopular:
        return s.Hw_Sec_Popular;
      case SectionType.topAnimeAiring:
        return s.Hw_Sec_Airing;
      case SectionType.topAnimeTV:
        return s.Hw_Sec_Tv;
      case SectionType.topAnimeMovie:
        return s.Hw_Sec_Movie;
      case SectionType.topAnimeSpecial:
        return s.Hw_Sec_Special;
      case SectionType.topManga:
        return s.Hw_Sec_Top_Manga;
      case SectionType.topMangaPopular:
        return s.Hw_Sec_Popular_Manga;
      case SectionType.features:
        return s.Hw_Sec_Features;
      case SectionType.userList:
        final list = userCategory == 'manga' ? s.Hw_Sec_List_Manga : s.Hw_Sec_List_Anime;
        final labels = userCategory == 'manga' ? myMangaStatusMap : myAnimeStatusMap;
        final status = userStatus == null ? null : labels[userStatus];
        return status == null ? list : s.Hw_Sec_List_Status(list, status);
      case SectionType.forum:
        final board = boardId == null ? null : ForumConstants.boards[boardId];
        return board == null ? s.Hw_Sec_Forum : s.Hw_Sec_Forum_Board(board);
      case SectionType.topAnimeOva:
        return s.Hr_Sec_Ova;
      case SectionType.topAnimeOna:
        return s.Hr_Sec_Ona;
      case SectionType.topMangaOnly:
        return s.Hr_Sec_Manga_Only;
      case SectionType.topOneshots:
        return s.Hr_Sec_Oneshots;
      case SectionType.topDoujin:
        return s.Hr_Sec_Doujin;
      case SectionType.topLightNovels:
        return s.Hr_Sec_Light_Novels;
      case SectionType.topNovels:
        return s.Hr_Sec_Novels;
      case SectionType.topManhwa:
        return s.Hr_Sec_Manhwa;
      case SectionType.topManhua:
        return s.Hr_Sec_Manhua;
      case SectionType.topMangaFavorites:
        return s.Hr_Sec_Manga_Favorites;
      case SectionType.friendsActivity:
        return s.Mff_Sec_Friends_Activity;
    }
  }

  String getDisplayTitle() {
    if (customTitle != null && customTitle!.isNotEmpty) {
      return customTitle!;
    }
    return getDefaultTitle();
  }

  IconData getIcon() {
    switch (type) {
      case SectionType.news:
        return Icons.newspaper;
      case SectionType.seasonNow:
        return Icons.tv;
      case SectionType.suggested:
        return Icons.recommend;
      case SectionType.upcoming:
        return Icons.upcoming;
      case SectionType.topScore:
        return Icons.star;
      case SectionType.topFavorites:
        return Icons.favorite;
      case SectionType.topPopular:
        return Icons.trending_up;
      case SectionType.topAnimeAiring:
        return Icons.live_tv;
      case SectionType.topAnimeTV:
        return Icons.connected_tv;
      case SectionType.topAnimeMovie:
        return Icons.movie;
      case SectionType.topAnimeSpecial:
        return Icons.auto_awesome;
      case SectionType.topManga:
        return Icons.menu_book;
      case SectionType.topMangaPopular:
        return Icons.auto_stories;
      case SectionType.features:
        return Icons.featured_play_list;
      case SectionType.userList:
        return Icons.video_library_outlined;
      case SectionType.forum:
        return Icons.forum_outlined;
      case SectionType.topAnimeOva:
        return Icons.album_outlined;
      case SectionType.topAnimeOna:
        return Icons.public;
      case SectionType.topMangaOnly:
        return Icons.import_contacts;
      case SectionType.topOneshots:
        return Icons.looks_one_outlined;
      case SectionType.topDoujin:
        return Icons.brush_outlined;
      case SectionType.topLightNovels:
        return Icons.lightbulb_outline;
      case SectionType.topNovels:
        return Icons.book_outlined;
      case SectionType.topManhwa:
        return Icons.view_day_outlined;
      case SectionType.topManhua:
        return Icons.view_agenda_outlined;
      case SectionType.topMangaFavorites:
        return Icons.favorite_border;
      case SectionType.friendsActivity:
        return Icons.people_outline_rounded;
    }
  }
}

class MalHomePreferences {
  /// Legacy global preference key (pre-tracker-isolation).
  static const String legacyPrefsKey = 'mal_home_preferences';

  /// Base key for per-tracker storage (`home_preferences_v2:<tracker>`).
  static const String prefsKeyBase = 'home_preferences_v2';

  static const String _v2MigratedKey = 'home_preferences_v2_migrated';
  static const String _friendsActivityMigratedKey =
      'mal_home_migrated_friends_activity_v1';

  List<HomeSectionPreference> sections;
  HomePageTileSize tileSize;

  // Constructor with default values
  MalHomePreferences({
    List<HomeSectionPreference>? sections,
    this.tileSize = HomePageTileSize.l,
  }) : sections = sections ?? _getDefaultSections();

  /// Resolves [tracker] to a concrete tracker (never [AccountType.none]).
  /// Defaults to [UserManager.instance.currentTracker], falling back to
  /// [AccountType.myanimelist] when no tracker is active.
  static AccountType resolveTracker([AccountType? tracker]) {
    final effective = tracker ?? UserManager.instance.currentTracker;
    return effective == AccountType.none ? AccountType.myanimelist : effective;
  }

  /// Storage key (`home_preferences_v2:<tracker>`) for [tracker].
  static String storageKeyFor([AccountType? tracker]) =>
      TrackerScope.key(prefsKeyBase, resolveTracker(tracker));

  /// Default home preferences for [tracker] (only sections that [tracker] can fill).
  factory MalHomePreferences.defaultsFor(AccountType tracker) {
    final effective = resolveTracker(tracker);
    final supported = supportedHomeSectionsFor(effective).toSet();
    return MalHomePreferences(
      sections: [
        for (final s in _getDefaultSections())
          if (supported.contains(s.type)) s,
      ],
    );
  }

  /// Deep copy of this layout so edits do not mutate previous bloc states.
  MalHomePreferences copy() => MalHomePreferences(
        sections: [for (final s in sections) s.copy()],
        tileSize: tileSize,
      );

  // Default section order and settings
  static List<HomeSectionPreference> _getDefaultSections() {
    return [
      HomeSectionPreference(type: SectionType.news, itemCount: 10, cacheDurationHours: 8),
      HomeSectionPreference(
        type: SectionType.friendsActivity,
        itemCount: 15,
        cacheDurationHours: 3,
      ),
      HomeSectionPreference(type: SectionType.seasonNow, itemCount: 15),
      HomeSectionPreference(type: SectionType.suggested, itemCount: 15),
      HomeSectionPreference(type: SectionType.upcoming, itemCount: 15),
      HomeSectionPreference(type: SectionType.topScore, itemCount: 15),
      HomeSectionPreference(type: SectionType.topFavorites, itemCount: 15),
      HomeSectionPreference(type: SectionType.topPopular, itemCount: 15),
    ];
  }

  // Convert to JSON for storage
  Map<String, dynamic> toJson() {
    return {
      'sections': sections.map((section) => section.toJson()).toList(),
      'tileSize': tileSize.index,
    };
  }

  // Create from JSON when loading
  factory MalHomePreferences.fromJson(Map<String, dynamic> json) {
    final rawSections = json['sections'];
    return MalHomePreferences(
      sections: [
        if (rawSections is List)
          for (final section in rawSections)
            if (section is Map<String, dynamic>)
              if (HomeSectionPreference.tryFromJson(section) case final parsed?) parsed,
      ],
      tileSize: HomePageTileSize.values
              .elementAtOrNull(json['tileSize'] as int? ?? -1) ??
          HomePageTileSize.l,
    );
  }

  /// One-time migration from the legacy global `'mal_home_preferences'` key into
  /// every tracker's `home_preferences_v2:<tracker>` key that does not exist yet.
  /// Idempotent; leaves the legacy key intact until all trackers are seeded.
  static Future<void> _migrateLegacyIfNeeded(SharedPreferences prefs) async {
    if (prefs.getBool(_v2MigratedKey) == true) return;
    final legacyRaw = prefs.getString(legacyPrefsKey);
    if (legacyRaw == null) return;
    try {
      final decoded = jsonDecode(legacyRaw);
      if (decoded is! Map<String, dynamic>) return;
    } catch (_) {
      return;
    }
    for (final tracker in TrackerScope.trackers) {
      final key = TrackerScope.key(prefsKeyBase, tracker);
      if (!prefs.containsKey(key)) {
        await prefs.setString(key, legacyRaw);
      }
    }
    await prefs.setBool(_v2MigratedKey, true);
  }

  // Save preferences to SharedPreferences for [tracker] (defaults to active tracker).
  Future<void> save({AccountType? tracker}) async {
    final effectiveTracker = resolveTracker(tracker);
    final key = TrackerScope.key(prefsKeyBase, effectiveTracker);
    try {
      final prefs = await SharedPreferences.getInstance();
      await _migrateLegacyIfNeeded(prefs);
      final jsonString = jsonEncode(toJson());
      await prefs.setString(key, jsonString);
      if (effectiveTracker == AccountType.myanimelist) {
        await prefs.setBool(_friendsActivityMigratedKey, true);
      }
    } catch (e) {
      debugPrint('Error saving home preferences for ${effectiveTracker.name}: $e');
      // Rethrow to handle in UI
      rethrow;
    }
  }

  // Load preferences from SharedPreferences for [tracker] (defaults to active tracker).
  static Future<MalHomePreferences> load({AccountType? tracker}) async {
    final effectiveTracker = resolveTracker(tracker);
    final key = TrackerScope.key(prefsKeyBase, effectiveTracker);
    try {
      final prefs = await SharedPreferences.getInstance();
      await _migrateLegacyIfNeeded(prefs);
      final jsonString = prefs.getString(key);

      if (jsonString != null) {
        final Map<String, dynamic> jsonMap = jsonDecode(jsonString);
        final loaded = MalHomePreferences.fromJson(jsonMap);
        // Existing MAL installs saved before SectionType.friendsActivity existed get it once
        // right after the news row; if the user removes or disables it later, we respect that.
        if (effectiveTracker == AccountType.myanimelist &&
            prefs.getBool(_friendsActivityMigratedKey) != true) {
          final hasFriends =
              loaded.sections.any((s) => s.type == SectionType.friendsActivity);
          if (!hasFriends) {
            final newsIndex =
                loaded.sections.indexWhere((s) => s.type == SectionType.news);
            final insertAt = newsIndex >= 0 ? newsIndex + 1 : 0;
            loaded.sections.insert(
              insertAt,
              HomeSectionPreference(
                type: SectionType.friendsActivity,
                itemCount: 15,
                cacheDurationHours: 3,
              ),
            );
            await prefs.setString(key, jsonEncode(loaded.toJson()));
          }
          await prefs.setBool(_friendsActivityMigratedKey, true);
        }
        return loaded;
      }
    } catch (e) {
      debugPrint('Error loading home preferences for ${effectiveTracker.name}: $e');
      // Don't rethrow, just return defaults for this tracker
    }

    return MalHomePreferences.defaultsFor(effectiveTracker);
  }

  /// Resets [tracker]'s persisted home layout to its defaults (other trackers untouched).
  static Future<MalHomePreferences> resetToDefault({AccountType? tracker}) async {
    final effectiveTracker = resolveTracker(tracker);
    final defaults = MalHomePreferences.defaultsFor(effectiveTracker);
    await defaults.save(tracker: effectiveTracker);
    return defaults;
  }

  // Reset to default preferences
  void reset({AccountType? tracker}) {
    final defaults = tracker == null
        ? MalHomePreferences()
        : MalHomePreferences.defaultsFor(tracker);
    sections = defaults.sections;
    tileSize = HomePageTileSize.l;
  }
}
