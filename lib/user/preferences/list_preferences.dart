import 'package:equatable/equatable.dart';
import 'package:mywatchlist/user/preferences/content_card_props.dart';
import 'package:mywatchlist/user/preferences/json_read.dart';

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

  /// Custom card layouts of the list; empty = the built-in display types only.
  final List<ContentCardProps> cardProfiles;

  /// Size of the list rows (compact, comfortable, spacious): row height and cover grow by
  /// this factor, for small screens or large text. 1 = the built-in size.
  final double cardScale;

  /// The sizes offered in the list preferences.
  static const List<double> cardScales = [1.0, 1.15, 1.3, 1.5];

  const ListPreferences({
    this.defaultCategory = ListCategory.none,
    this.defaultAnimeTab = noDefaultTab,
    this.defaultMangaTab = noDefaultTab,
    this.cardProfiles = const [],
    this.cardScale = 1.0,
  });

  ListPreferences copyWith({
    ListCategory? defaultCategory,
    String? defaultAnimeTab,
    String? defaultMangaTab,
    List<ContentCardProps>? cardProfiles,
    double? cardScale,
  }) =>
      ListPreferences(
        defaultCategory: defaultCategory ?? this.defaultCategory,
        defaultAnimeTab: defaultAnimeTab ?? this.defaultAnimeTab,
        defaultMangaTab: defaultMangaTab ?? this.defaultMangaTab,
        cardProfiles: cardProfiles != null ? List.unmodifiable(cardProfiles) : this.cardProfiles,
        cardScale: cardScale ?? this.cardScale,
      );

  /// The card profile with [id], or null.
  ContentCardProps? cardProfile(String id) {
    for (final profile in cardProfiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'defaultCategory': defaultCategory.name,
        'defaultAnimeTab': defaultAnimeTab,
        'defaultMangaTab': defaultMangaTab,
        'cardProfiles': cardProfiles.map((e) => e.toJson()).toList(),
        'cardScale': cardScale,
      };

  factory ListPreferences.fromJson(Map<String, dynamic> json) {
    const d = ListPreferences();
    return ListPreferences(
      defaultCategory: readEnum(json, 'defaultCategory', ListCategory.values, d.defaultCategory),
      defaultAnimeTab: readString(json, 'defaultAnimeTab', d.defaultAnimeTab),
      defaultMangaTab: readString(json, 'defaultMangaTab', d.defaultMangaTab),
      cardProfiles: List.unmodifiable(
          readMapList(json, 'cardProfiles').map(ContentCardProps.fromJson)),
      cardScale: readDouble(json, 'cardScale', d.cardScale).clamp(1.0, 2.0).toDouble(),
    );
  }

  @override
  List<Object?> get props =>
      [defaultCategory, defaultAnimeTab, defaultMangaTab, cardProfiles, cardScale];
}
