// ignore_for_file: constant_identifier_names

import 'package:equatable/equatable.dart';
import 'package:mwl_commons/mwl_commons.dart' show LinkType;
import 'package:mywatchlist/constants/constants.dart' show DisplayType, TitleLang;
import 'package:mywatchlist/user/preferences/json_read.dart';

/// Page shown when the app opens (DAL `startUpPageMobile` / `startUpPageTablet`).
///
/// The app shell maps each value to its own destination and falls back to [home] when a
/// destination does not exist on the current layout or tracker.
enum StartupPage { home, explore, userList, forum, profile, calendar, search }

/// Number of list statuses drawn in the stats chart (watching, completed, on hold, dropped,
/// plan to watch), in that order.
const int statsChartColorCount = 5;

/// Where saved pictures go (Settings > Downloads): the gallery (`Pictures/<folder>`) or
/// the Downloads folder (`Download/<folder>`). Android 10+ writes there through MediaStore,
/// without a storage permission; any other folder would need one.
enum DownloadLocation { pictures, downloads }

/// Folder name used when the user leaves it empty.
const String defaultDownloadFolder = 'MyWatchList';

/// A stats chart colour slot left to the theme.
const int themeChartColor = -1;

/// User preferences of DailyAL's "User preferences" page (DAL `UserPreferences`).
///
/// Language, theme, font and background live in `LanguageBloc` / `ThemeBloc`; the home page
/// layout lives in `HomePreferencesBloc`. Everything else DAL keeps in its user preferences is
/// here.
class GeneralPreferences extends Equatable {
  /// Title shown for an anime or a manga everywhere (DAL `preferredAnimeTitle`, default Romaji).
  final TitleLang preferredTitle;
  final StartupPage startupPage;

  /// Show adult (NSFW) entries in search, rankings and seasonal lists.
  final bool nsfw;

  /// Show the anime/manga info card on list and search tiles.
  final bool showAnimeMangaCard;

  /// Play trailers in the embedded YouTube player instead of opening YouTube.
  final bool allowYoutubePlayer;

  /// Show the priority of each entry in the user list.
  final bool showPriority;
  final bool autoTranslateSynopsis;

  /// Set the start date when an entry moves to watching/reading and the finish date when it
  /// moves to completed.
  final bool autoAddStartEndDate;

  /// Show the next episode and its countdown in the user list.
  final bool showAiringInfo;

  /// ARGB colour per list status in the stats chart ([statsChartColorCount] slots,
  /// [themeChartColor] = theme colour).
  final List<int> statsChartColors;

  /// Genres, media types, sources and studios of the profile stats shown as a radar chart
  /// (DailyAL's) instead of the ranked list; each card can still switch.
  final bool statsBreakdownChart;

  /// On another user's list, the signed-in user's own status and score on each title, and a
  /// filter by what both lists hold.
  final bool showMyListOnProfiles;

  /// Link group opened first in the "Available at" section of a detail page.
  final LinkType preferredLinkType;

  /// Display used by list pages until the user picks another one.
  final DisplayType defaultDisplayType;

  /// Dub information (DAL "Dub" settings).
  final bool showDubStatus;
  final String dubLanguage;
  final int dubIconStyle;
  final int dubMinSourceCount;

  /// Forum posts show only the last quote of a reply (DailyAL `showOnlyLastQuote`).
  final bool showOnlyLastQuote;

  /// User profiles open with their header expanded (DailyAL `detailsExpanded`).
  final bool detailsExpanded;

  /// Settings > Downloads.
  final DownloadLocation downloadLocation;
  final String downloadFolder;

  const GeneralPreferences({
    this.preferredTitle = TitleLang.ro,
    this.startupPage = StartupPage.home,
    this.nsfw = false,
    this.showAnimeMangaCard = false,
    this.allowYoutubePlayer = false,
    this.showPriority = false,
    this.autoTranslateSynopsis = false,
    this.autoAddStartEndDate = true,
    this.showAiringInfo = false,
    this.statsBreakdownChart = false,
    this.showMyListOnProfiles = true,
    this.statsChartColors = const [
      themeChartColor,
      themeChartColor,
      themeChartColor,
      themeChartColor,
      themeChartColor,
    ],
    this.preferredLinkType = LinkType.streaming,
    this.defaultDisplayType = DisplayType.list_vert,
    this.showDubStatus = false,
    this.dubLanguage = 'english',
    this.dubIconStyle = 0,
    this.dubMinSourceCount = 1,
    this.showOnlyLastQuote = true,
    this.detailsExpanded = true,
    this.downloadLocation = DownloadLocation.pictures,
    this.downloadFolder = defaultDownloadFolder,
  });

  /// Colour of stats chart slot [index], or null when the theme colour applies.
  int? statsChartColor(int index) {
    if (index < 0 || index >= statsChartColors.length) return null;
    final color = statsChartColors[index];
    return color == themeChartColor ? null : color;
  }

  GeneralPreferences copyWith({
    TitleLang? preferredTitle,
    StartupPage? startupPage,
    bool? nsfw,
    bool? showAnimeMangaCard,
    bool? allowYoutubePlayer,
    bool? showPriority,
    bool? autoTranslateSynopsis,
    bool? autoAddStartEndDate,
    bool? showAiringInfo,
    List<int>? statsChartColors,
    bool? statsBreakdownChart,
    bool? showMyListOnProfiles,
    LinkType? preferredLinkType,
    DisplayType? defaultDisplayType,
    bool? showDubStatus,
    String? dubLanguage,
    int? dubIconStyle,
    int? dubMinSourceCount,
    bool? showOnlyLastQuote,
    bool? detailsExpanded,
    DownloadLocation? downloadLocation,
    String? downloadFolder,
  }) {
    return GeneralPreferences(
      preferredTitle: preferredTitle ?? this.preferredTitle,
      startupPage: startupPage ?? this.startupPage,
      nsfw: nsfw ?? this.nsfw,
      showAnimeMangaCard: showAnimeMangaCard ?? this.showAnimeMangaCard,
      allowYoutubePlayer: allowYoutubePlayer ?? this.allowYoutubePlayer,
      showPriority: showPriority ?? this.showPriority,
      autoTranslateSynopsis: autoTranslateSynopsis ?? this.autoTranslateSynopsis,
      autoAddStartEndDate: autoAddStartEndDate ?? this.autoAddStartEndDate,
      showAiringInfo: showAiringInfo ?? this.showAiringInfo,
      statsBreakdownChart: statsBreakdownChart ?? this.statsBreakdownChart,
      showMyListOnProfiles: showMyListOnProfiles ?? this.showMyListOnProfiles,
      statsChartColors: statsChartColors != null
          ? List.unmodifiable(_normalizeChartColors(statsChartColors))
          : this.statsChartColors,
      preferredLinkType: preferredLinkType ?? this.preferredLinkType,
      defaultDisplayType: defaultDisplayType ?? this.defaultDisplayType,
      showDubStatus: showDubStatus ?? this.showDubStatus,
      dubLanguage: dubLanguage ?? this.dubLanguage,
      dubIconStyle: dubIconStyle ?? this.dubIconStyle,
      dubMinSourceCount: dubMinSourceCount ?? this.dubMinSourceCount,
      showOnlyLastQuote: showOnlyLastQuote ?? this.showOnlyLastQuote,
      detailsExpanded: detailsExpanded ?? this.detailsExpanded,
      downloadLocation: downloadLocation ?? this.downloadLocation,
      downloadFolder: downloadFolder ?? this.downloadFolder,
    );
  }

  /// Returns a copy with chart slot [index] set to [color] (null = theme colour).
  GeneralPreferences withStatsChartColor(int index, int? color) {
    final colors = List<int>.of(statsChartColors);
    if (index < 0 || index >= colors.length) return this;
    colors[index] = color ?? themeChartColor;
    return copyWith(statsChartColors: colors);
  }

  Map<String, dynamic> toJson() => {
        'preferredTitle': preferredTitle.name,
        'startupPage': startupPage.name,
        'nsfw': nsfw,
        'showAnimeMangaCard': showAnimeMangaCard,
        'allowYoutubePlayer': allowYoutubePlayer,
        'showPriority': showPriority,
        'autoTranslateSynopsis': autoTranslateSynopsis,
        'autoAddStartEndDate': autoAddStartEndDate,
        'showAiringInfo': showAiringInfo,
        'statsChartColors': statsChartColors,
        'statsBreakdownChart': statsBreakdownChart,
        'showMyListOnProfiles': showMyListOnProfiles,
        'preferredLinkType': preferredLinkType.name,
        'defaultDisplayType': defaultDisplayType.name,
        'showDubStatus': showDubStatus,
        'dubLanguage': dubLanguage,
        'dubIconStyle': dubIconStyle,
        'dubMinSourceCount': dubMinSourceCount,
        'showOnlyLastQuote': showOnlyLastQuote,
        'detailsExpanded': detailsExpanded,
        'downloadLocation': downloadLocation.name,
        'downloadFolder': downloadFolder,
      };

  factory GeneralPreferences.fromJson(Map<String, dynamic> json) {
    const d = GeneralPreferences();
    return GeneralPreferences(
      preferredTitle: readEnum(json, 'preferredTitle', TitleLang.values, d.preferredTitle),
      startupPage: readEnum(json, 'startupPage', StartupPage.values, d.startupPage),
      nsfw: readBool(json, 'nsfw', d.nsfw),
      showAnimeMangaCard: readBool(json, 'showAnimeMangaCard', d.showAnimeMangaCard),
      allowYoutubePlayer: readBool(json, 'allowYoutubePlayer', d.allowYoutubePlayer),
      showPriority: readBool(json, 'showPriority', d.showPriority),
      autoTranslateSynopsis: readBool(json, 'autoTranslateSynopsis', d.autoTranslateSynopsis),
      autoAddStartEndDate: readBool(json, 'autoAddStartEndDate', d.autoAddStartEndDate),
      showAiringInfo: readBool(json, 'showAiringInfo', d.showAiringInfo),
      statsBreakdownChart: readBool(json, 'statsBreakdownChart', d.statsBreakdownChart),
      showMyListOnProfiles: readBool(json, 'showMyListOnProfiles', d.showMyListOnProfiles),
      statsChartColors: List.unmodifiable(
          _normalizeChartColors(readIntList(json, 'statsChartColors', d.statsChartColors))),
      preferredLinkType:
          readEnum(json, 'preferredLinkType', LinkType.values, d.preferredLinkType),
      defaultDisplayType:
          readEnum(json, 'defaultDisplayType', DisplayType.values, d.defaultDisplayType),
      showDubStatus: readBool(json, 'showDubStatus', d.showDubStatus),
      dubLanguage: readString(json, 'dubLanguage', d.dubLanguage),
      dubIconStyle: readInt(json, 'dubIconStyle', d.dubIconStyle),
      dubMinSourceCount: readInt(json, 'dubMinSourceCount', d.dubMinSourceCount),
      showOnlyLastQuote: readBool(json, 'showOnlyLastQuote', d.showOnlyLastQuote),
      detailsExpanded: readBool(json, 'detailsExpanded', d.detailsExpanded),
      downloadLocation:
          readEnum(json, 'downloadLocation', DownloadLocation.values, d.downloadLocation),
      downloadFolder: readString(json, 'downloadFolder', d.downloadFolder),
    );
  }

  /// Exactly [statsChartColorCount] slots: extra ones dropped, missing ones left to the theme.
  static List<int> _normalizeChartColors(List<int> colors) => List.generate(
        statsChartColorCount,
        (i) => i < colors.length ? colors[i] : themeChartColor,
      );

  @override
  List<Object?> get props => [
        preferredTitle,
        startupPage,
        nsfw,
        showAnimeMangaCard,
        allowYoutubePlayer,
        showPriority,
        autoTranslateSynopsis,
        autoAddStartEndDate,
        showAiringInfo,
        statsChartColors,
        statsBreakdownChart,
        showMyListOnProfiles,
        preferredLinkType,
        defaultDisplayType,
        showDubStatus,
        dubLanguage,
        dubIconStyle,
        dubMinSourceCount,
        showOnlyLastQuote,
        detailsExpanded,
        downloadLocation,
        downloadFolder,
      ];
}
