import 'package:equatable/equatable.dart';
import 'package:mywatchlist/data/services/user/preferences/json_read.dart';

/// Category the user list opens on (DAL `defaultTab`).
enum ListCategory { none, anime, manga }

/// User list preferences (DAL "List preferences").
class ListPreferences extends Equatable {
  /// Value of [defaultAnimeTab] / [defaultMangaTab] when no tab is forced.
  static const String noDefaultTab = 'none';

  /// [ListCategory.none] keeps the list's own choice.
  final ListCategory defaultCategory;

  /// Status tab the anime (manga) list opens on, as a MAL list status (`watching`, `all`…)
  /// or [noDefaultTab].
  final String defaultAnimeTab;
  final String defaultMangaTab;

  /// Size of the list rows (compact, comfortable, spacious): row height and cover grow by
  /// this factor, for small screens or large text. 1 = the built-in size.
  final double cardScale;

  /// The sizes offered in the list preferences.
  static const List<double> cardScales = [1.0, 1.15, 1.3, 1.5];

  /// A/B toggle for the redesigned Comfortable grid card (poster progress bar,
  /// score/members pill, countdown, and dropshadowed episode count).
  final bool newComfortableGrid;

  const ListPreferences({
    this.defaultCategory = ListCategory.none,
    this.defaultAnimeTab = noDefaultTab,
    this.defaultMangaTab = noDefaultTab,
    this.cardScale = 1.0,
    this.newComfortableGrid = true,
  });

  ListPreferences copyWith({
    ListCategory? defaultCategory,
    String? defaultAnimeTab,
    String? defaultMangaTab,
    double? cardScale,
    bool? newComfortableGrid,
  }) =>
      ListPreferences(
        defaultCategory: defaultCategory ?? this.defaultCategory,
        defaultAnimeTab: defaultAnimeTab ?? this.defaultAnimeTab,
        defaultMangaTab: defaultMangaTab ?? this.defaultMangaTab,
        cardScale: cardScale ?? this.cardScale,
        newComfortableGrid: newComfortableGrid ?? this.newComfortableGrid,
      );

  Map<String, dynamic> toJson() => {
        'defaultCategory': defaultCategory.name,
        'defaultAnimeTab': defaultAnimeTab,
        'defaultMangaTab': defaultMangaTab,
        'cardScale': cardScale,
        'newComfortableGrid': newComfortableGrid,
      };

  factory ListPreferences.fromJson(Map<String, dynamic> json) {
    const d = ListPreferences();
    return ListPreferences(
      defaultCategory: readEnum(json, 'defaultCategory', ListCategory.values, d.defaultCategory),
      defaultAnimeTab: readString(json, 'defaultAnimeTab', d.defaultAnimeTab),
      defaultMangaTab: readString(json, 'defaultMangaTab', d.defaultMangaTab),
      cardScale: readDouble(json, 'cardScale', d.cardScale).clamp(1.0, 2.0).toDouble(),
      newComfortableGrid: readBool(json, 'newComfortableGrid', d.newComfortableGrid),
    );
  }

  @override
  List<Object?> get props => [
        defaultCategory,
        defaultAnimeTab,
        defaultMangaTab,
        cardScale,
        newComfortableGrid,
      ];
}
