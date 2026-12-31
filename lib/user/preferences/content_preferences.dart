import 'package:equatable/equatable.dart';
import 'package:mywatchlist/constants/constants.dart' show TabType;
import 'package:mywatchlist/user/preferences/json_read.dart';

/// Time zone used to display airing times (DAL `TimezonePref`).
enum TimezonePref { utc, jst, local }

/// What tapping the quick-add (`+`) button on an unadded card does.
enum QuickAddAction { addToList, openSheet }

/// Screen corner of the floating music player (openings and endings, #500).
enum ThemePlayerCorner { topLeft, topRight, bottomLeft, bottomRight }

/// One section of the anime/manga detail page: its place is its index in the list.
class DetailTabPreference extends Equatable {
  final TabType tabType;
  final bool visible;

  const DetailTabPreference(this.tabType, {this.visible = true});

  DetailTabPreference copyWith({bool? visible}) =>
      DetailTabPreference(tabType, visible: visible ?? this.visible);

  Map<String, dynamic> toJson() => {'tabType': tabType.name, 'visibility': visible};

  /// Null when the saved tab no longer exists.
  static DetailTabPreference? tryFromJson(Map<String, dynamic> json) {
    final name = json['tabType'];
    for (final type in TabType.values) {
      if (type.name == name) {
        return DetailTabPreference(type, visible: readBool(json, 'visibility', true));
      }
    }
    return null;
  }

  @override
  List<Object?> get props => [tabType, visible];
}

/// Default section order of the anime detail page (DAL order, plus MWL's Staff and
/// Episodes sections).
final List<TabType> defaultAnimeTabOrder = List.unmodifiable(
    ContentPreferences.defaultAnimeTabs.map((tab) => tab.tabType));

/// Default section order of the manga detail page (no Media nor Staff).
final List<TabType> defaultMangaTabOrder = List.unmodifiable(
    ContentPreferences.defaultMangaTabs.map((tab) => tab.tabType));

/// Anime/manga page preferences (DAL "Anime/Manga settings", `AnimeMangaPagePreferences`
/// and the detail-page flags of DAL `UserPreferences`).
class ContentPreferences extends Equatable {
  /// Countdown to the next episode on the detail page (DAL `showCountDownInDetailed`).
  final bool showCountdownOnDetail;

  /// Blurred cover behind the detail page (DAL `showAnimeMangaBg`).
  final bool showDetailBackground;
  final bool showPrivateNotes;

  /// Hide the user's score everywhere it is shown.
  final bool hideScore;

  /// Hide forums on the home page (chip, section, startup page).
  final bool hideForums;

  /// Hide clubs on the home page (chip).
  final bool hideClubs;

  /// Where else forums and clubs are hidden: [hideForums] / [hideClubs] cover the home
  /// page (chips, sections, startup page); these cover anime pages, search and profiles.
  final bool hideForumsOnDetail;
  final bool hideForumsInSearch;
  final bool hideClubsOnDetail;
  final bool hideClubsInSearch;
  final bool hideClubsOnProfiles;

  /// The seasonal page applies the same filter to every season.
  final bool globalSeasonalFilter;
  final TimezonePref timezone;

  /// Status given to an entry added from a detail page, as a MAL list status
  /// (`watching`, `plan_to_watch`, `reading`, `plan_to_read`…); other trackers map it.
  final String defaultAnimeAddStatus;
  final String defaultMangaAddStatus;

  /// What tapping the `+` button on a card not yet on the user's list does.
  final QuickAddAction quickAddAction;

  /// Order and visibility of the detail page sections.
  final List<DetailTabPreference> animeTabs;
  final List<DetailTabPreference> mangaTabs;

  /// Where the floating music player sits; dragging it to another corner saves that corner.
  final ThemePlayerCorner themePlayerCorner;

  const ContentPreferences({
    this.showCountdownOnDetail = true,
    this.showDetailBackground = true,
    this.showPrivateNotes = false,
    this.hideScore = false,
    this.hideForums = false,
    this.hideClubs = false,
    this.hideForumsOnDetail = false,
    this.hideForumsInSearch = false,
    this.hideClubsOnDetail = false,
    this.hideClubsInSearch = false,
    this.hideClubsOnProfiles = false,
    this.globalSeasonalFilter = false,
    this.timezone = TimezonePref.local,
    this.defaultAnimeAddStatus = 'watching',
    this.defaultMangaAddStatus = 'reading',
    this.quickAddAction = QuickAddAction.addToList,
    this.animeTabs = defaultAnimeTabs,
    this.mangaTabs = defaultMangaTabs,
    this.themePlayerCorner = ThemePlayerCorner.bottomLeft,
  });

  static const List<DetailTabPreference> defaultAnimeTabs = [
    DetailTabPreference(TabType.Synopsis),
    DetailTabPreference(TabType.Media),
    DetailTabPreference(TabType.Related),
    DetailTabPreference(TabType.Episodes),
    DetailTabPreference(TabType.Adaptations),
    DetailTabPreference(TabType.Reviews),
    DetailTabPreference(TabType.Recommendations),
    DetailTabPreference(TabType.Interest_Stacks),
    DetailTabPreference(TabType.Characters),
    DetailTabPreference(TabType.Staff),
    DetailTabPreference(TabType.Forums),
    DetailTabPreference(TabType.Clubs),
    DetailTabPreference(TabType.Pictures),
    DetailTabPreference(TabType.News),
    DetailTabPreference(TabType.Featured_Articles),
    DetailTabPreference(TabType.User_Updates),
    DetailTabPreference(TabType.Stats),
    DetailTabPreference(TabType.ScoreStats),
    DetailTabPreference(TabType.More_Info),
  ];
  static const List<DetailTabPreference> defaultMangaTabs = [
    DetailTabPreference(TabType.Synopsis),
    DetailTabPreference(TabType.Related),
    DetailTabPreference(TabType.Adaptations),
    DetailTabPreference(TabType.Reviews),
    DetailTabPreference(TabType.Recommendations),
    DetailTabPreference(TabType.Interest_Stacks),
    DetailTabPreference(TabType.Characters),
    DetailTabPreference(TabType.Pictures),
    DetailTabPreference(TabType.Related_Anime),
    DetailTabPreference(TabType.Forums),
    DetailTabPreference(TabType.Clubs),
    DetailTabPreference(TabType.News),
    DetailTabPreference(TabType.Featured_Articles),
    DetailTabPreference(TabType.User_Updates),
    DetailTabPreference(TabType.Stats),
    DetailTabPreference(TabType.ScoreStats),
    DetailTabPreference(TabType.More_Info),
  ];

  /// Visible sections of the anime (or manga) detail page, in the user's order.
  List<TabType> visibleTabs({required bool manga}) => [
        for (final tab in manga ? mangaTabs : animeTabs)
          if (tab.visible) tab.tabType,
      ];

  ContentPreferences copyWith({
    bool? showCountdownOnDetail,
    bool? showDetailBackground,
    bool? showPrivateNotes,
    bool? hideScore,
    bool? hideForums,
    bool? hideClubs,
    bool? hideForumsOnDetail,
    bool? hideForumsInSearch,
    bool? hideClubsOnDetail,
    bool? hideClubsInSearch,
    bool? hideClubsOnProfiles,
    bool? globalSeasonalFilter,
    TimezonePref? timezone,
    String? defaultAnimeAddStatus,
    String? defaultMangaAddStatus,
    QuickAddAction? quickAddAction,
    List<DetailTabPreference>? animeTabs,
    List<DetailTabPreference>? mangaTabs,
    ThemePlayerCorner? themePlayerCorner,
  }) {
    return ContentPreferences(
      showCountdownOnDetail: showCountdownOnDetail ?? this.showCountdownOnDetail,
      showDetailBackground: showDetailBackground ?? this.showDetailBackground,
      showPrivateNotes: showPrivateNotes ?? this.showPrivateNotes,
      hideScore: hideScore ?? this.hideScore,
      hideForums: hideForums ?? this.hideForums,
      hideClubs: hideClubs ?? this.hideClubs,
      hideForumsOnDetail: hideForumsOnDetail ?? this.hideForumsOnDetail,
      hideForumsInSearch: hideForumsInSearch ?? this.hideForumsInSearch,
      hideClubsOnDetail: hideClubsOnDetail ?? this.hideClubsOnDetail,
      hideClubsInSearch: hideClubsInSearch ?? this.hideClubsInSearch,
      hideClubsOnProfiles: hideClubsOnProfiles ?? this.hideClubsOnProfiles,
      globalSeasonalFilter: globalSeasonalFilter ?? this.globalSeasonalFilter,
      timezone: timezone ?? this.timezone,
      defaultAnimeAddStatus: defaultAnimeAddStatus ?? this.defaultAnimeAddStatus,
      defaultMangaAddStatus: defaultMangaAddStatus ?? this.defaultMangaAddStatus,
      quickAddAction: quickAddAction ?? this.quickAddAction,
      animeTabs: animeTabs != null
          ? List.unmodifiable(completeTabs(animeTabs, defaultAnimeTabOrder))
          : this.animeTabs,
      mangaTabs: mangaTabs != null
          ? List.unmodifiable(completeTabs(mangaTabs, defaultMangaTabOrder))
          : this.mangaTabs,
      themePlayerCorner: themePlayerCorner ?? this.themePlayerCorner,
    );
  }

  Map<String, dynamic> toJson() => {
        'showCountdownOnDetail': showCountdownOnDetail,
        'showDetailBackground': showDetailBackground,
        'showPrivateNotes': showPrivateNotes,
        'hideScore': hideScore,
        'hideForums': hideForums,
        'hideClubs': hideClubs,
        'hideForumsOnDetail': hideForumsOnDetail,
        'hideForumsInSearch': hideForumsInSearch,
        'hideClubsOnDetail': hideClubsOnDetail,
        'hideClubsInSearch': hideClubsInSearch,
        'hideClubsOnProfiles': hideClubsOnProfiles,
        'globalSeasonalFilter': globalSeasonalFilter,
        'timezone': timezone.name,
        'defaultAnimeAddStatus': defaultAnimeAddStatus,
        'defaultMangaAddStatus': defaultMangaAddStatus,
        'quickAddAction': quickAddAction.name,
        'animeTabs': animeTabs.map((e) => e.toJson()).toList(),
        'mangaTabs': mangaTabs.map((e) => e.toJson()).toList(),
        'themePlayerCorner': themePlayerCorner.name,
      };

  factory ContentPreferences.fromJson(Map<String, dynamic> json) {
    const d = ContentPreferences();
    List<DetailTabPreference> tabs(String key, List<TabType> defaults) {
      if (json[key] is! List) {
        return identical(defaults, defaultMangaTabOrder) ? d.mangaTabs : d.animeTabs;
      }
      final saved = readMapList(json, key)
          .map(DetailTabPreference.tryFromJson)
          .whereType<DetailTabPreference>()
          .toList();
      return List.unmodifiable(completeTabs(saved, defaults));
    }

    return ContentPreferences(
      showCountdownOnDetail: readBool(json, 'showCountdownOnDetail', d.showCountdownOnDetail),
      showDetailBackground: readBool(json, 'showDetailBackground', d.showDetailBackground),
      showPrivateNotes: readBool(json, 'showPrivateNotes', d.showPrivateNotes),
      hideScore: readBool(json, 'hideScore', d.hideScore),
      hideForums: readBool(json, 'hideForums', d.hideForums),
      hideClubs: readBool(json, 'hideClubs', d.hideClubs),
      hideForumsOnDetail: readBool(json, 'hideForumsOnDetail', d.hideForumsOnDetail),
      hideForumsInSearch: readBool(json, 'hideForumsInSearch', d.hideForumsInSearch),
      hideClubsOnDetail: readBool(json, 'hideClubsOnDetail', d.hideClubsOnDetail),
      hideClubsInSearch: readBool(json, 'hideClubsInSearch', d.hideClubsInSearch),
      hideClubsOnProfiles: readBool(json, 'hideClubsOnProfiles', d.hideClubsOnProfiles),
      globalSeasonalFilter: readBool(json, 'globalSeasonalFilter', d.globalSeasonalFilter),
      timezone: readEnum(json, 'timezone', TimezonePref.values, d.timezone),
      defaultAnimeAddStatus: readString(json, 'defaultAnimeAddStatus', d.defaultAnimeAddStatus),
      defaultMangaAddStatus: readString(json, 'defaultMangaAddStatus', d.defaultMangaAddStatus),
      quickAddAction: readEnum(json, 'quickAddAction', QuickAddAction.values, d.quickAddAction),
      animeTabs: tabs('animeTabs', defaultAnimeTabOrder),
      mangaTabs: tabs('mangaTabs', defaultMangaTabOrder),
      themePlayerCorner:
          readEnum(json, 'themePlayerCorner', ThemePlayerCorner.values, d.themePlayerCorner),
    );
  }

  /// Keeps the saved order, drops duplicates and appends every default section the saved
  /// list does not know yet (a section added by a later version shows up, visible). A new
  /// `ScoreStats` section goes right after `Stats`, as in DailyAL, and a new `Episodes`
  /// section right after `Related`.
  /// Where a tab missing from a saved order goes: after the first of these
  /// tabs present in it (manga pages have no Episodes).
  static const Map<TabType, List<TabType>> _insertAfter = {
    TabType.ScoreStats: [TabType.Stats],
    TabType.Episodes: [TabType.Related],
    TabType.Adaptations: [TabType.Episodes, TabType.Related],
    TabType.Clubs: [TabType.Forums],
  };

  static List<DetailTabPreference> completeTabs(
      List<DetailTabPreference> saved, List<TabType> defaults) {
    final allowed = defaults.toSet();
    final result = <DetailTabPreference>[];
    final seen = <TabType>{};
    for (final tab in saved) {
      if (allowed.contains(tab.tabType) && seen.add(tab.tabType)) {
        result.add(tab);
      }
    }
    for (final type in defaults) {
      if (seen.contains(type)) continue;
      seen.add(type);
      var anchorIndex = -1;
      for (final anchor in _insertAfter[type] ?? const <TabType>[]) {
        anchorIndex = result.indexWhere((t) => t.tabType == anchor);
        if (anchorIndex != -1) break;
      }
      if (anchorIndex != -1) {
        result.insert(anchorIndex + 1, DetailTabPreference(type));
      } else {
        result.add(DetailTabPreference(type));
      }
    }
    return result;
  }

  @override
  List<Object?> get props => [
        showCountdownOnDetail,
        showDetailBackground,
        showPrivateNotes,
        hideScore,
        hideForums,
        hideClubs,
        hideForumsOnDetail,
        hideForumsInSearch,
        hideClubsOnDetail,
        hideClubsInSearch,
        hideClubsOnProfiles,
        globalSeasonalFilter,
        timezone,
        defaultAnimeAddStatus,
        defaultMangaAddStatus,
        quickAddAction,
        animeTabs,
        mangaTabs,
        themePlayerCorner,
      ];
}
