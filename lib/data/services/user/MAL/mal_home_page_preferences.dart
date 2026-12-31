import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' hide myAnimeStatusMap;
import 'package:mywatchlist/domain/models/enums.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/explore/views/seasonal/season_utils.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_api.dart';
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

  /// The latest list updates of the user's MAL friends (MAL's list RSS feeds).
  friendsActivity,

  /// 7-day "Airing this week" poster calendar strip for the user's airing list.
  airingCalendar,
}

/// Bounds of the per-section item count (the slider of the home settings). MAL's ranking,
/// seasonal and suggestion endpoints all accept that many in one call.
const int kHomeRowMinItems = 5;
const int kHomeRowMaxItems = 30;

/// The order of the kinds in the "section type" picker: anime rows, then manga rows, then the
/// others (the enum order is the storage order and cannot be regrouped).
const List<SectionType> kSectionPickerOrder = [
  SectionType.airingCalendar,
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
  SectionType.forum,
  SectionType.friendsActivity,
  SectionType.news,
  SectionType.features,
];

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
        return s.Mn_Tab_Friends;
      case SectionType.airingCalendar:
        return s.Upv2_Airing_This_Week;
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
        return Icons.people_alt_outlined;
      case SectionType.airingCalendar:
        return Icons.calendar_month_rounded;
    }
  }
}

class MalHomePreferences {
  List<HomeSectionPreference> sections;
  HomePageTileSize tileSize;

  // Constructor with default values
  MalHomePreferences({
    List<HomeSectionPreference>? sections,
    this.tileSize = HomePageTileSize.l,
  }) : sections = sections ?? _getDefaultSections();

  // Default section order and settings
  static List<HomeSectionPreference> _getDefaultSections() {
    return [
      HomeSectionPreference(type: SectionType.airingCalendar, itemCount: 7),
      HomeSectionPreference(type: SectionType.news, itemCount: 10, cacheDurationHours: 8),
      HomeSectionPreference(type: SectionType.friendsActivity, itemCount: 15),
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
      _friendsAddedKey: true,
      _calendarAddedKey: true,
    };
  }

  /// Set once the Friends activity row has been offered to a saved layout (#339): it is added
  /// after the news once, and a user who removes it keeps it removed.
  static const String _friendsAddedKey = 'friendsActivityAdded';

  /// Set once the Airing this week calendar strip has been offered to a saved layout:
  /// added at the top once, and a user who removes it keeps it removed.
  static const String _calendarAddedKey = 'airingCalendarAdded';

  /// [sections] with the Friends activity row after the news (or first), when missing.
  @visibleForTesting
  static List<HomeSectionPreference> withFriendsRow(List<HomeSectionPreference> sections) {
    if (sections.any((s) => s.type == SectionType.friendsActivity)) return sections;
    final news = sections.indexWhere((s) => s.type == SectionType.news);
    return [...sections]..insert(news + 1, HomeSectionPreference(type: SectionType.friendsActivity, itemCount: 15));
  }

  /// [sections] with the Airing this week calendar strip at the top, when missing.
  @visibleForTesting
  static List<HomeSectionPreference> withCalendarRow(List<HomeSectionPreference> sections) {
    if (sections.any((s) => s.type == SectionType.airingCalendar)) return sections;
    return [
      HomeSectionPreference(type: SectionType.airingCalendar, itemCount: 7),
      ...sections,
    ];
  }

  // Create from JSON when loading
  factory MalHomePreferences.fromJson(Map<String, dynamic> json) {
    final saved = [
      for (final section in json['sections'] as List)
        if (section is Map<String, dynamic>)
          if (HomeSectionPreference.tryFromJson(section) case final parsed?) parsed,
    ];
    final withFriends = json[_friendsAddedKey] == true ? saved : withFriendsRow(saved);
    final withCalendar =
        json[_calendarAddedKey] == true ? withFriends : withCalendarRow(withFriends);
    return MalHomePreferences(
      sections: withCalendar,
      tileSize: switch (json['tileSize']) {
        final int i when i >= 0 && i < HomePageTileSize.values.length => HomePageTileSize.values[i],
        _ => HomePageTileSize.l,
      },
    );
  }

  /// The key that stored the one layout every tracker shared before #348.
  static const String legacyKey = 'mal_home_preferences';

  /// Where [tracker]'s layout is saved (owner rule: each tracker is its own app, with its own
  /// home layout). Null or none = the legacy shared key.
  static String storageKey(AccountType? tracker) =>
      tracker == null || tracker == AccountType.none ? legacyKey : '$legacyKey:${tracker.name}';

  // Save preferences to SharedPreferences
  Future<void> save({AccountType? tracker}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey(tracker), jsonEncode(toJson()));
    } catch (e) {
      debugPrint('Error saving MAL home preferences: $e');
      rethrow;
    }
  }

  /// [tracker]'s layout. A tracker without its own yet starts from the shared layout saved
  /// before #348 (each tracker gets its own copy the first time it saves), else the defaults.
  static Future<MalHomePreferences> load({AccountType? tracker}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString(storageKey(tracker)) ?? prefs.getString(legacyKey);
      if (jsonString != null) {
        final Map<String, dynamic> jsonMap = jsonDecode(jsonString);
        return MalHomePreferences.fromJson(jsonMap);
      }
    } catch (e) {
      debugPrint('Error loading MAL home preferences: $e');
    }
    return MalHomePreferences();
  }


  // Reset to default preferences
  void reset() {
    sections = _getDefaultSections();
    tileSize = HomePageTileSize.l;
  }
}
