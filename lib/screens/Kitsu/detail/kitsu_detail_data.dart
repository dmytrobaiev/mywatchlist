import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart' show KitsuMyEntry;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;

enum KitsuDetailLoadState { loading, loaded, failed, notFound }

/// Kitsu's two rankings of a title: by rating (`averageRatingRank`) and by members
/// (`userCountRank`).
enum KitsuRanking { rated, popular }

/// The title languages of the page's switch: Kitsu's `en` (translated), `en_jp` (romanized),
/// `ja_jp` (original script) and the canonical title. The page opens on the account's title
/// preference (`titleLanguagePreference`).
enum KitsuTitleLang { en, enJp, jaJp, canonical }

/// The language of Kitsu's `titleLanguagePreference` (`CANONICAL`, `ROMANIZED`, `LOCALIZED`);
/// null for the canonical title (and signed out).
KitsuTitleLang? kitsuPreferredLang(String? preference) => switch (preference?.toUpperCase()) {
      'ROMANIZED' => KitsuTitleLang.enJp,
      'LOCALIZED' => KitsuTitleLang.en,
      _ => null,
    };

/// Everything the Kitsu title page shows, as it arrives: Kitsu's title ([KitsuMediaDetail],
/// one request), the user's entry and favourite, the rating histogram (read when its section
/// nears) and what the user changed from the page.
///
/// Immutable: the screen replaces it with [copyWith], the sections are pure functions of it.
@immutable
class KitsuDetailData {
  final KitsuMediaKind kind;

  /// The id or slug the page was opened with.
  final String key;

  /// The tile that was tapped, shown while the page loads.
  final String? fallbackTitle;
  final String? fallbackPoster;

  final KitsuMediaDetail? detail;
  final KitsuDetailLoadState state;
  final bool signedIn;

  /// The user's library entry (null = not in the library) once [entryKnown].
  final KitsuMyEntry? entry;
  final bool entryKnown;

  /// The user's favourite of the title (null = not a favourite) once [favouriteKnown].
  final String? favouriteId;
  final bool favouriteKnown;

  /// The favourites the user added (+1) or removed (-1) since the title was read.
  final int favouritesDelta;

  final KitsuRatingFrequencies? ratings;

  const KitsuDetailData({
    required this.kind,
    required this.key,
    this.fallbackTitle,
    this.fallbackPoster,
    this.detail,
    this.state = KitsuDetailLoadState.loading,
    this.signedIn = false,
    this.entry,
    this.entryKnown = false,
    this.favouriteId,
    this.favouriteKnown = false,
    this.favouritesDelta = 0,
    this.ratings,
  });

  static const Object _keep = Object();

  KitsuDetailData copyWith({
    KitsuMediaDetail? detail,
    KitsuDetailLoadState? state,
    Object? entry = _keep,
    bool? entryKnown,
    Object? favouriteId = _keep,
    bool? favouriteKnown,
    int? favouritesDelta,
    KitsuRatingFrequencies? ratings,
  }) =>
      KitsuDetailData(
        kind: kind,
        key: key,
        fallbackTitle: fallbackTitle,
        fallbackPoster: fallbackPoster,
        detail: detail ?? this.detail,
        state: state ?? this.state,
        signedIn: signedIn,
        entry: identical(entry, _keep) ? this.entry : entry as KitsuMyEntry?,
        entryKnown: entryKnown ?? this.entryKnown,
        favouriteId: identical(favouriteId, _keep) ? this.favouriteId : favouriteId as String?,
        favouriteKnown: favouriteKnown ?? this.favouriteKnown,
        favouritesDelta: favouritesDelta ?? this.favouritesDelta,
        ratings: ratings ?? this.ratings,
      );

  bool get hasContent => detail != null;
  bool get isAnime => (detail?.kind ?? kind) == KitsuMediaKind.anime;

  /// The Kitsu id once the title is read.
  String? get id => detail?.id;

  String get pageUrl => KitsuMediaFormat.pageUrl(kind, detail?.slug ?? key);

  /// Kitsu's poster, else the tapped tile's.
  String? get posterUrl => detail?.poster?.url ?? fallbackPoster;

  /// Kitsu's cover picture (`bannerImage`, the site's cover); the header falls back to the poster.
  String? get bannerUrl => detail?.banner?.url;

  bool get isFavourite => favouriteId != null;

  int get favourites => ((detail?.favoritesCount ?? 0) + favouritesDelta).clamp(0, 1 << 31).toInt();

  /// The user's progress, 0 off the library.
  int get progress => entry?.progress ?? 0;

  /// Whether the user has seen unit [number] (episode or chapter).
  bool watched(int number) {
    final e = entry;
    if (e == null) return false;
    return e.status == ListEntryStatus.completed || number <= e.progress;
  }

  String? _titleOf(KitsuTitleLang lang) => switch (lang) {
        KitsuTitleLang.en => detail?.titles.translated,
        KitsuTitleLang.enJp => detail?.titles.romanized,
        KitsuTitleLang.jaJp => detail?.titles.original,
        KitsuTitleLang.canonical => detail?.titles.canonical,
      };

  /// The languages the switch offers: the ones the title has, without the same title twice
  /// (the canonical title is nearly always one of the others).
  List<KitsuTitleLang> get titleLangs {
    if (detail == null) return const [];
    final seen = <String>{};
    final langs = [
      for (final l in KitsuTitleLang.values)
        if (_titleOf(l) case final t? when seen.add(t)) l,
    ];
    return langs.length < 2 ? const [] : langs;
  }

  /// The switch's language for the account's [preferred] one: that language when the title
  /// has it, else the one showing the canonical title.
  KitsuTitleLang? initialLang(KitsuTitleLang? preferred) {
    final d = detail;
    if (d == null) return null;
    final langs = titleLangs;
    if (preferred != null && _titleOf(preferred) != null) {
      final title = _titleOf(preferred);
      for (final l in langs) {
        if (_titleOf(l) == title) return l;
      }
    }
    for (final l in langs) {
      if (_titleOf(l) == d.titles.canonical) return l;
    }
    return langs.isEmpty ? null : langs.first;
  }

  /// The page's title in [lang]; the canonical one when [lang] is null or missing.
  String titleIn(KitsuTitleLang? lang) {
    final d = detail;
    if (d == null) return fallbackTitle ?? '';
    return (lang == null ? null : _titleOf(lang)) ?? d.titles.display;
  }
}
