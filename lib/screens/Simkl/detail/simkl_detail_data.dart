import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show TitleLang;
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';
import 'package:mywatchlist/services/api/meta/meta_api.dart' show MetaArt;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

enum SimklDetailLoadState { loading, loaded, failed, notFound }

/// Everything the Simkl title page shows, as it arrives: the Simkl record and episodes (API),
/// the simkl.com page (watchers, counters, reviews, tags, links, studios), the TMDB bundle
/// through the metadata API, the logos and banner (`/art/simkl`) and the user's list entry.
///
/// Immutable: the screen replaces it with [copyWith] when a source answers, and the sections
/// are pure functions of it.
@immutable
class SimklDetailData {
  final int simklId;
  final SimklKind kind;
  final String? slug;

  /// The tile that was tapped, shown while the record loads.
  final String? fallbackTitle;
  final String? fallbackPoster;
  final String? heroTag;

  final SimklTitle? title;
  final SimklDetailLoadState state;
  final Object? error;
  final List<SimklEpisode>? episodes;
  final SimklTitlePage? page;

  /// The simkl.com page is still loading (its sections are not known yet).
  final bool pageLoading;
  final SimklTmdbTitle? tmdb;

  /// The TMDB bundle is still loading (the header keeps its place for the logo).
  final bool tmdbPending;
  final MetaArt? art;
  final bool artPending;

  final bool signedIn;

  /// The list was read (an absent [entry] then means "not on the list").
  final bool listKnown;
  final ListEntryView? entry;

  /// The user's list by Simkl id (progress and status of the linked titles).
  final Map<int, ListEntryView> byId;

  /// ISO 3166-1 country of the where-to-watch offers and the age rating (`FR`).
  final String country;

  /// The app's language as the metadata API reads it (`fr`, `pt-BR`).
  final String language;

  const SimklDetailData({
    required this.simklId,
    this.kind = SimklKind.anime,
    this.slug,
    this.fallbackTitle,
    this.fallbackPoster,
    this.heroTag,
    this.title,
    this.state = SimklDetailLoadState.loading,
    this.error,
    this.episodes,
    this.page,
    this.pageLoading = true,
    this.tmdb,
    this.tmdbPending = false,
    this.art,
    this.artPending = false,
    this.signedIn = false,
    this.listKnown = false,
    this.entry,
    this.byId = const {},
    this.country = 'US',
    this.language = 'en',
  });

  static const Object _keep = Object();

  SimklDetailData copyWith({
    SimklTitle? title,
    SimklDetailLoadState? state,
    Object? error = _keep,
    List<SimklEpisode>? episodes,
    SimklTitlePage? page,
    bool? pageLoading,
    Object? tmdb = _keep,
    bool? tmdbPending,
    Object? art = _keep,
    bool? artPending,
    bool? signedIn,
    bool? listKnown,
    Object? entry = _keep,
    Map<int, ListEntryView>? byId,
  }) =>
      SimklDetailData(
        simklId: simklId,
        kind: kind,
        slug: slug,
        fallbackTitle: fallbackTitle,
        fallbackPoster: fallbackPoster,
        heroTag: heroTag,
        title: title ?? this.title,
        state: state ?? this.state,
        error: identical(error, _keep) ? this.error : error,
        episodes: episodes ?? this.episodes,
        page: page ?? this.page,
        pageLoading: pageLoading ?? this.pageLoading,
        tmdb: identical(tmdb, _keep) ? this.tmdb : tmdb as SimklTmdbTitle?,
        tmdbPending: tmdbPending ?? this.tmdbPending,
        art: identical(art, _keep) ? this.art : art as MetaArt?,
        artPending: artPending ?? this.artPending,
        signedIn: signedIn ?? this.signedIn,
        listKnown: listKnown ?? this.listKnown,
        entry: identical(entry, _keep) ? this.entry : entry as ListEntryView?,
        byId: byId ?? this.byId,
        country: country,
        language: language,
      );

  bool get hasContent => title != null;

  /// A movie, or an anime movie: one viewing, no episodes, TMDB movie.
  bool get isMovie => kind == SimklKind.movie || title?.animeType?.toLowerCase() == 'movie';
  bool get isAnime => kind == SimklKind.anime;
  bool get isShow => kind == SimklKind.tv;

  /// The TMDB entry of the title, null without a TMDB id.
  SimklTmdbTarget? get tmdbTarget {
    final t = title;
    if (t == null) return null;
    return SimklTmdbTarget.of(t.externalIds, movie: isMovie);
  }

  String get pageUrl => kind.pageUrl(simklId, title?.slug ?? slug);

  /// Simkl's poster, else TMDB's, else the tapped tile's.
  String? get coverUrl => title?.posterUrl ?? tmdb?.posterUrl ?? fallbackPoster;

  /// The wide picture behind the header: meta's banner, else TMDB's backdrop, else Simkl's
  /// fanart.
  String? get bannerUrl => art?.background ?? tmdb?.backdropUrl ?? title?.fanartUrl;

  /// The logo for the title language: meta's (English for romaji), else TMDB's.
  String? logoFor(TitleLang lang) {
    final code = lang == TitleLang.ja ? (tmdb?.originalLanguage ?? 'ja') : 'en';
    return art?.logoFor(code) ?? tmdb?.logoFor(code);
  }

  /// The title languages the switch offers: romaji (anime with one), English, original.
  List<TitleLang> get titleLangs {
    final t = title;
    if (t == null) return const [];
    final langs = <TitleLang>[
      if (isAnime) TitleLang.ro,
      if (!isAnime || (t.enTitle != null && t.enTitle != romajiTitle)) TitleLang.en,
      if (originalTitle != null && originalTitle != romajiTitle) TitleLang.ja,
    ];
    return langs.length < 2 ? const [] : langs;
  }

  /// An anime's romanised title: Simkl's `title_romaji`, else its default title (romaji for
  /// anime).
  String? get romajiTitle => title?.titleRomaji ?? title?.defaultTitle ?? title?.title;

  /// The title in its original script (TMDB's original title when it differs).
  String? get originalTitle {
    final o = tmdb?.originalTitle;
    final base = title?.defaultTitle ?? title?.title;
    if (o != null && o != base && o != title?.enTitle) return o;
    return null;
  }

  /// The page's title in [lang]: romaji, English (Simkl's `en_title`, else its default title,
  /// else TMDB's), the original one; the profile's pick when [lang] is null.
  String titleIn(TitleLang? lang) {
    final t = title;
    if (t == null) return fallbackTitle ?? '';
    return switch (lang) {
      TitleLang.ro => romajiTitle ?? t.title,
      TitleLang.en => t.enTitle ?? (isAnime ? null : (t.defaultTitle ?? tmdb?.title)) ?? t.defaultTitle ?? t.title,
      TitleLang.ja => originalTitle ?? t.title,
      null => t.title,
    };
  }

  /// The language the page opens on: the profile's pick (romaji / English / original).
  TitleLang? get initialLang {
    final langs = titleLangs;
    if (langs.isEmpty) return null;
    final t = title!;
    if (originalTitle != null && t.title == originalTitle) return TitleLang.ja;
    if (isAnime && (t.title == romajiTitle || t.title == t.defaultTitle)) return TitleLang.ro;
    return langs.contains(TitleLang.en) ? TitleLang.en : langs.first;
  }

  /// Every picture of the cover's gallery: the poster first, then TMDB's posters.
  List<String> get galleryUrls {
    final urls = <String>[
      if (coverUrl case final c?) c,
      for (final p in tmdb?.posters ?? const <SimklTmdbImage>[])
        if (p.large case final u?) u,
    ];
    return urls.toSet().toList();
  }

  /// The synopsis in the reader's language: TMDB's translation when the app is not in English,
  /// else Simkl's overview, else TMDB's.
  String? get synopsis {
    final simkl = title?.overview;
    final tm = tmdb;
    if (!language.startsWith('en') && tm != null) {
      final translated = tm.translationFor(language)?.overview ?? tm.overview;
      if (translated != null && tm.translationFor(language) != null) return translated;
    }
    return simkl ?? tm?.overview;
  }

  /// TMDB's tagline in the reader's language.
  String? get tagline => tmdb?.tagline;
}
