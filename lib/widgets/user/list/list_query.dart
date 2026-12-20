import 'package:flutter/material.dart';
import 'package:mywatchlist/cache/dub_info.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/search/search_catalog.dart' show SearchCatalog;
import 'package:mywatchlist/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/widgets/common/select/select_option.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Sort keys understood by [sortEntries] (stable: they are saved).
abstract final class ListSortKeys {
  static const updated = 'list_updated_at';
  static const score = 'list_score';
  static const title = 'title';
  static const releaseStart = 'start_date';
  static const releaseEnd = 'end_date';
  static const progress = 'progress';
  static const mean = 'mean';
  static const members = 'num_list_users';
  static const scorers = 'num_scoring_users';
  static const popularity = 'popularity';
  static const total = 'total';
  static const priority = 'priority';
  static const listStart = 'list_start_date';
  static const nextAiring = 'next_airing';
  static const unseen = 'unseen';
}

/// Facet keys understood by [filterEntries].
abstract final class ListFacetKeys {
  static const media = 'media';
  static const release = 'release';
  static const genre = 'genre';
  static const year = 'year';
  static const season = 'season';
  static const episodes = 'episodes';
  static const episodeLength = 'episode_length';
  static const score = 'score';
  static const priority = 'priority';
  static const source = 'source';
  static const rating = 'rating';
  static const studio = 'studio';
  static const author = 'author';
  static const repeating = 'repeating';
  static const unseen = 'unseen';

  /// MyDubList status (`dubbed`, `partial`); offered only while the dub setting is on.
  static const dub = 'dub';
}

/// The sort options every tracker can offer (computed on the device), for
/// [isAnime]; the first is the default.
List<ListSortOption> standardSortOptions({required bool isAnime}) => [
      ListSortOption(
        ListSortKeys.updated,
        S.current.UserList_Sort_Updated,
        icon: Icons.schedule_rounded,
        descendingLabel: S.current.Upv2_Filter_Recent,
        ascendingLabel: S.current.Upv2_Filter_Oldest,
      ),
      ListSortOption(
        ListSortKeys.score,
        S.current.UserList_Sort_My_Score,
        icon: Icons.star_outline_rounded,
        descendingLabel: S.current.Upv2_Filter_Highest,
        ascendingLabel: S.current.Upv2_Filter_Lowest,
      ),
      ListSortOption(
        ListSortKeys.title,
        S.current.UserList_Sort_Title,
        defaultDirection: SortDirection.ascending,
        icon: Icons.title_rounded,
        ascendingLabel: S.current.Upv2_Filter_A_To_Z,
        descendingLabel: S.current.Upv2_Filter_Z_To_A,
      ),
      ListSortOption(
        ListSortKeys.progress,
        isAnime ? S.current.UserList_Sort_Episodes_Seen : S.current.UserList_Sort_Chapters_Read,
        icon: isAnime ? Icons.tv_rounded : Icons.menu_book_outlined,
        descendingLabel: S.current.Upv2_Filter_Highest,
        ascendingLabel: S.current.Upv2_Filter_Lowest,
      ),
      if (isAnime)
        ListSortOption(
          ListSortKeys.unseen,
          S.current.UserList_Sort_Unseen,
          icon: Icons.mark_unread_chat_alt_outlined,
          descendingLabel: S.current.Upv2_Filter_Highest,
          ascendingLabel: S.current.Upv2_Filter_Lowest,
        ),
      if (isAnime)
        ListSortOption(
          ListSortKeys.nextAiring,
          S.current.UserList_Sort_Next_Airing,
          defaultDirection: SortDirection.ascending,
          icon: Icons.upcoming_outlined,
          ascendingLabel: S.current.Upv2_Filter_Recent,
          descendingLabel: S.current.Upv2_Filter_Oldest,
        ),
      ListSortOption(
        ListSortKeys.priority,
        S.current.UserList_Sort_Priority,
        icon: Icons.flag_outlined,
        descendingLabel: S.current.Upv2_Filter_Highest,
        ascendingLabel: S.current.Upv2_Filter_Lowest,
      ),
      ListSortOption(
        ListSortKeys.mean,
        S.current.UserList_Sort_Mean,
        icon: Icons.star_half_rounded,
        descendingLabel: S.current.Upv2_Filter_Highest,
        ascendingLabel: S.current.Upv2_Filter_Lowest,
      ),
      ListSortOption(
        ListSortKeys.members,
        S.current.UserList_Sort_Members,
        icon: Icons.group_outlined,
        descendingLabel: S.current.Upv2_Filter_Highest,
        ascendingLabel: S.current.Upv2_Filter_Lowest,
      ),
      ListSortOption(
        ListSortKeys.scorers,
        S.current.UserList_Sort_Scorers,
        icon: Icons.how_to_vote_outlined,
        descendingLabel: S.current.Upv2_Filter_Highest,
        ascendingLabel: S.current.Upv2_Filter_Lowest,
      ),
      ListSortOption(
        ListSortKeys.popularity,
        S.current.UserList_Sort_Popularity,
        icon: Icons.trending_up_rounded,
        descendingLabel: S.current.Upv2_Filter_Highest,
        ascendingLabel: S.current.Upv2_Filter_Lowest,
      ),
      ListSortOption(
        ListSortKeys.total,
        isAnime ? S.current.UserList_Sort_Total_Episodes : S.current.UserList_Sort_Total_Chapters,
        icon: Icons.format_list_numbered_rounded,
        descendingLabel: S.current.Upv2_Filter_Highest,
        ascendingLabel: S.current.Upv2_Filter_Lowest,
      ),
      ListSortOption(
        ListSortKeys.releaseStart,
        isAnime ? S.current.UserList_Sort_Aired_From : S.current.UserList_Sort_Published_From,
        icon: Icons.calendar_today_outlined,
        descendingLabel: S.current.Upv2_Filter_Recent,
        ascendingLabel: S.current.Upv2_Filter_Oldest,
      ),
      ListSortOption(
        ListSortKeys.releaseEnd,
        isAnime ? S.current.UserList_Sort_Aired_To : S.current.UserList_Sort_Published_To,
        icon: Icons.event_available_outlined,
        descendingLabel: S.current.Upv2_Filter_Recent,
        ascendingLabel: S.current.Upv2_Filter_Oldest,
      ),
      ListSortOption(
        ListSortKeys.listStart,
        S.current.UserList_Sort_My_Start,
        icon: Icons.play_arrow_outlined,
        descendingLabel: S.current.Upv2_Filter_Recent,
        ascendingLabel: S.current.Upv2_Filter_Oldest,
      ),
    ];

/// Translated media type (`tv` → "TV", `light_novel` → "Light novel").
String mediaTypeLabel(String type) => switch (type) {
      'tv' => S.current.UserList_Media_Tv,
      'movie' => S.current.UserList_Media_Movie,
      'ova' => 'OVA',
      'ona' => 'ONA',
      'special' => S.current.UserList_Media_Special,
      'tv_special' => S.current.UserList_Media_Tv_Special,
      'music' => S.current.UserList_Media_Music,
      'cm' => S.current.UserList_Media_Cm,
      'pv' => 'PV',
      'manga' => S.current.UserList_Media_Manga,
      'novel' => S.current.UserList_Media_Novel,
      'light_novel' => S.current.UserList_Media_Light_Novel,
      'one_shot' => S.current.UserList_Media_One_Shot,
      'doujinshi' => S.current.UserList_Media_Doujinshi,
      'manhwa' => S.current.UserList_Media_Manhwa,
      'manhua' => S.current.UserList_Media_Manhua,
      'oel' => 'OEL',
      'unknown' || '' => S.current.UserList_Media_Unknown,
      _ => type.replaceAll('_', ' ').toUpperCase(),
    };

String releaseStateLabel(ReleaseState state, {required bool isAnime}) => switch (state) {
      ReleaseState.releasing =>
        isAnime ? S.current.UserList_Release_Airing : S.current.UserList_Release_Publishing,
      ReleaseState.finished => S.current.UserList_Release_Finished,
      ReleaseState.notYetReleased =>
        isAnime ? S.current.UserList_Release_Not_Aired : S.current.UserList_Release_Not_Published,
      ReleaseState.onHiatus => S.current.UserList_Release_Hiatus,
      ReleaseState.unknown => S.current.UserList_Media_Unknown,
    };

String priorityLabel(int priority) => switch (priority) {
      2 => S.current.UserList_Priority_High,
      1 => S.current.UserList_Priority_Medium,
      _ => S.current.UserList_Priority_Low,
    };

/// Seasons in calendar order (`winter`, `spring`, `summer`, `fall`).
const List<String> _seasonOrder = ['winter', 'spring', 'summer', 'fall'];

/// Season name of [e] (`winter`..`fall`), or null when unknown.
String? _seasonNameOf(ListEntryView e) {
  final direct = e.startSeason?.toLowerCase();
  if (direct != null && _seasonOrder.contains(direct)) return direct;
  final start = e.releaseStart;
  if (start != null && start.length >= 7) {
    final month = int.tryParse(start.substring(5, 7));
    if (month != null) {
      if (month <= 3) return 'winter';
      if (month <= 6) return 'spring';
      if (month <= 9) return 'summer';
      return 'fall';
    }
  }
  return null;
}

/// Legacy `YYYY:season` key (kept for backwards compatibility with saved filters).
String? _legacySeasonKey(ListEntryView e) {
  final season = e.startSeason?.toLowerCase();
  final year = e.startSeasonYear;
  if (season == null || year == null || !_seasonOrder.contains(season)) return null;
  return '$year:$season';
}

String _seasonNameLabel(String season) => switch (season) {
      'winter' => S.current.Explore_Season_Winter,
      'spring' => S.current.Explore_Season_Spring,
      'summer' => S.current.Explore_Season_Summer,
      _ => S.current.Explore_Season_Fall,
    };

int? _yearOf(ListEntryView e) {
  if (e.startSeasonYear != null) return e.startSeasonYear;
  final start = e.releaseStart;
  if (start != null && start.length >= 4) {
    return int.tryParse(start.substring(0, 4));
  }
  return null;
}

/// MAL age ratings, mildest first.
const List<String> _ratingOrder = ['g', 'pg', 'pg_13', 'r', 'r+', 'rx'];

String _ratingLabel(String rating) => switch (rating) {
      'g' => S.current.Mi_Rating_G,
      'pg' => S.current.Mi_Rating_Pg,
      'pg_13' => S.current.Mi_Rating_Pg_13,
      'r' => S.current.Mi_Rating_R,
      'r+' => S.current.Mi_Rating_R_Plus,
      'rx' => S.current.Mi_Rating_Rx,
      _ => rating.replaceAll('_', '-').toUpperCase(),
    };

String? _ratingOf(ListEntryView e) {
  final r = e.ageRating?.trim().toLowerCase();
  return r == null || r.isEmpty ? null : r;
}

String? _sourceOf(ListEntryView e) {
  final s = e.source?.trim().toLowerCase();
  return s == null || s.isEmpty ? null : s;
}

String _sourceLabel(String source) => switch (source) {
      'original' => S.current.Mi_Source_Original,
      'manga' => S.current.Mi_Source_Manga,
      '4_koma_manga' => S.current.Mi_Source_Four_Koma,
      'web_manga' => S.current.Mi_Source_Web_Manga,
      'digital_manga' => S.current.Mi_Source_Digital_Manga,
      'novel' => S.current.Mi_Source_Novel,
      'light_novel' => S.current.Mi_Source_Light_Novel,
      'visual_novel' => S.current.Mi_Source_Visual_Novel,
      'game' => S.current.Mi_Source_Game,
      'card_game' => S.current.Mi_Source_Card_Game,
      'book' => S.current.Mi_Source_Book,
      'picture_book' => S.current.Mi_Source_Picture_Book,
      'radio' => S.current.Mi_Source_Radio,
      'music' => S.current.Mi_Source_Music,
      'web_novel' => S.current.Mi_Source_Web_Novel,
      'mixed_media' => S.current.Mi_Source_Mixed_Media,
      'other' => S.current.Mi_Source_Other,
      _ => source.replaceAll('_', ' '),
    };

/// Legacy score buckets (kept for matching older saved list filters).
String _scoreBucketOf(int score) => score >= 9
    ? '9'
    : score >= 7
        ? '7'
        : score >= 5
            ? '5'
            : score >= 1
                ? '1'
                : '0';

/// The name of genre [name] in the app language, or [name] when it is not a MAL genre.
String genreLabelOf(String name, {required bool isAnime}) {
  final id = SearchCatalog.genreId(name, manga: !isAnime);
  return id == null ? name : SearchCatalog.genreLabel(id, manga: !isAnime);
}

/// Groups [sortedGenres] into Genres, Themes, Demographics, Explicit using
/// [SearchCatalog.genreGroups].
List<ListFacetGroup> _groupGenres(
  List<String> sortedGenres,
  Map<String, String> labels, {
  required bool isAnime,
}) {
  final catalog = SearchCatalog.genreGroups(manga: !isAnime);
  // SearchCatalog returns [Genres(0), Explicit(1), Themes(2), Demographics(3)].
  // Present them in the order: Genres, Themes, Demographics, Explicit.
  final ordered = [
    if (catalog.isNotEmpty) catalog[0],
    if (catalog.length > 2) catalog[2],
    if (catalog.length > 3) catalog[3],
    if (catalog.length > 1) catalog[1],
  ];

  final buckets = [for (var i = 0; i < ordered.length; i++) <SelectOption<String>>[]];
  final assigned = <String>{};

  for (final g in sortedGenres) {
    final id = SearchCatalog.genreId(g, manga: !isAnime);
    if (id == null) continue;
    for (var i = 0; i < ordered.length; i++) {
      if (ordered[i].ids.contains(id)) {
        buckets[i].add(SelectOption(g, labels[g]!));
        assigned.add(g);
        break;
      }
    }
  }
  // Unmapped tracker-specific genres fall into the primary Genres section.
  for (final g in sortedGenres) {
    if (!assigned.contains(g) && buckets.isNotEmpty) {
      buckets[0].add(SelectOption(g, labels[g]!));
    }
  }

  return [
    for (var i = 0; i < ordered.length; i++)
      if (buckets[i].isNotEmpty) ListFacetGroup(ordered[i].title, buckets[i]),
  ];
}

/// Filter facets built from the loaded [entries] in the redesigned sheet order:
/// Genres, Format, Status, Year, Season, Episodes, Episode length, Score,
/// Priority, Source, Age rating, Studio/Author (+ Rewatching, Unseen, Dub).
List<ListFilterFacet> facetsFor(
  Iterable<ListEntryView> entries, {
  required bool isAnime,
  DateTime? now,
}) {
  final media = <String>{};
  final release = <ReleaseState>{};
  final genres = <String>{};
  final seasons = <String>{};
  final studios = <String>{};
  final authors = <String>{};
  final ratings = <String>{};
  final sources = <String>{};
  var hasYear = false;
  var hasEpisodes = false;
  var hasEpisodeLength = false;
  var hasScore = false;

  for (final e in entries) {
    media.add(e.mediaType ?? 'unknown');
    release.add(e.releaseState);
    genres.addAll(e.genres);
    final season = _seasonNameOf(e);
    if (season != null) seasons.add(season);
    studios.addAll(e.studios.where((s) => s.isNotEmpty));
    authors.addAll(e.authors.where((a) => a.isNotEmpty));
    final rating = _ratingOf(e);
    if (rating != null) ratings.add(rating);
    final source = _sourceOf(e);
    if (source != null) sources.add(source);
    if (_yearOf(e) != null) hasYear = true;
    if (e.total > 0) hasEpisodes = true;
    if (e.episodeSeconds > 0) hasEpisodeLength = true;
    if (e.meanScore != null || e.score > 0) hasScore = true;
  }

  final sortedMedia = media.toList()
    ..sort((a, b) => mediaTypeLabel(a).compareTo(mediaTypeLabel(b)));
  final genreLabels = {for (final g in genres) g: genreLabelOf(g, isAnime: isAnime)};
  final sortedGenres = genres.toList()
    ..sort((a, b) => genreLabels[a]!.toLowerCase().compareTo(genreLabels[b]!.toLowerCase()));
  final genreGroups = _groupGenres(sortedGenres, genreLabels, isAnime: isAnime);
  int byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
  final sortedStudios = studios.toList()..sort(byName);
  final sortedAuthors = authors.toList()..sort(byName);
  final sortedSources = sources.toList()
    ..sort((a, b) => _sourceLabel(a).toLowerCase().compareTo(_sourceLabel(b).toLowerCase()));
  int rank(String r) {
    final i = _ratingOrder.indexOf(r);
    return i < 0 ? _ratingOrder.length : i;
  }

  final sortedRatings = ratings.toList()..sort((a, b) => rank(a).compareTo(rank(b)));
  final currentYear = (now ?? DateTime.now()).year;
  final maxYear = (currentYear + 1).toDouble();

  return [
    if (sortedGenres.isNotEmpty)
      ListFilterFacet(
        key: ListFacetKeys.genre,
        label: S.current.UserList_Facet_Genres,
        icon: Icons.category_outlined,
        options: [for (final g in sortedGenres) SelectOption(g, genreLabels[g]!)],
        groups: genreGroups,
        hint: S.current.Upv2_Filter_Genres_Hint,
        allowExclude: true,
        matchAll: true,
        picker: true,
      ),
    if (sortedMedia.length > 1)
      ListFilterFacet(
        key: ListFacetKeys.media,
        label: S.current.Upv2_Filter_Format,
        icon: isAnime ? Icons.tv_rounded : Icons.menu_book_outlined,
        options: [for (final m in sortedMedia) SelectOption(m, mediaTypeLabel(m))],
        allowExclude: true,
      ),
    if (release.length > 1)
      ListFilterFacet(
        key: ListFacetKeys.release,
        label: S.current.Upv2_Filter_Status,
        icon: Icons.sensors_rounded,
        options: [
          for (final r in ReleaseState.values)
            if (release.contains(r))
              SelectOption(r.name, releaseStateLabel(r, isAnime: isAnime)),
        ],
        allowExclude: true,
      ),
    if (hasYear)
      ListFilterFacet(
        key: ListFacetKeys.year,
        label: S.current.Upv2_Filter_Year,
        icon: Icons.calendar_today_outlined,
        range: ListRangeSpec(
          min: 1940,
          max: maxYear,
          divisions: (maxYear - 1940).round(),
          presets: [
            const ListRangePreset('2020s', min: 2020),
            const ListRangePreset('2010s', min: 2010, max: 2019),
            const ListRangePreset('2000s', min: 2000, max: 2009),
            const ListRangePreset('1990s', min: 1990, max: 1999),
            ListRangePreset(S.current.Upv2_Filter_Before_1990, max: 1989),
          ],
        ),
      ),
    if (isAnime && seasons.isNotEmpty)
      ListFilterFacet(
        key: ListFacetKeys.season,
        label: S.current.Ltf_Facet_Season,
        icon: Icons.ac_unit_rounded,
        options: [
          for (final s in _seasonOrder) SelectOption(s, _seasonNameLabel(s)),
        ],
        allowExclude: true,
      ),
    if (hasEpisodes)
      ListFilterFacet(
        key: ListFacetKeys.episodes,
        label: isAnime ? S.current.Upv2_Filter_Episodes : S.current.Upv2_Filter_Chapters,
        icon: Icons.format_list_numbered_rounded,
        range: ListRangeSpec(
          min: 1,
          max: 100,
          divisions: 99,
          maxOpenEnded: true,
          presets: isAnime
              ? [
                  ListRangePreset(S.current.Upv2_Filter_Ep_Short, max: 12),
                  ListRangePreset(S.current.Upv2_Filter_Ep_One_Cour, min: 10, max: 14),
                  ListRangePreset(S.current.Upv2_Filter_Ep_Two_Cours, min: 20, max: 26),
                  ListRangePreset(S.current.Upv2_Filter_Ep_Long, min: 50),
                ]
              : [
                  ListRangePreset(S.current.Upv2_Filter_Ep_Short, max: 12),
                  ListRangePreset(S.current.Upv2_Filter_Ep_Long, min: 50),
                ],
        ),
      ),
    if (isAnime && hasEpisodeLength)
      ListFilterFacet(
        key: ListFacetKeys.episodeLength,
        label: S.current.Upv2_Filter_Episode_Length,
        icon: Icons.schedule_rounded,
        range: ListRangeSpec(
          min: 1,
          max: 60,
          divisions: 59,
          maxOpenEnded: true,
          formatValue: (v) => S.current.Upv2_Filter_Min_Unit(v.round()),
          presets: [
            ListRangePreset(S.current.Upv2_Filter_Len_Under_10, max: 10),
            ListRangePreset(S.current.Upv2_Filter_Len_About_24, min: 20, max: 28),
            ListRangePreset(S.current.Upv2_Filter_Len_Over_40, min: 40),
          ],
        ),
      ),
    if (hasScore)
      ListFilterFacet(
        key: ListFacetKeys.score,
        label: S.current.Upv2_Filter_Score,
        icon: Icons.star_outline_rounded,
        range: const ListRangeSpec(
          min: 0,
          max: 10,
          divisions: 20,
          isInteger: false,
          presets: [
            ListRangePreset('6+', min: 6),
            ListRangePreset('7+', min: 7),
            ListRangePreset('8+', min: 8),
            ListRangePreset('9+', min: 9),
          ],
        ),
      ),
    ListFilterFacet(
      key: ListFacetKeys.priority,
      label: S.current.UserList_Facet_Priority,
      icon: Icons.flag_outlined,
      options: [for (final p in const [2, 1, 0]) SelectOption('$p', priorityLabel(p))],
    ),
    if (sortedSources.isNotEmpty)
      ListFilterFacet(
        key: ListFacetKeys.source,
        label: S.current.Upv2_Filter_Source,
        icon: Icons.auto_stories_outlined,
        options: [for (final s in sortedSources) SelectOption(s, _sourceLabel(s))],
        allowExclude: true,
      ),
    if (sortedRatings.isNotEmpty)
      ListFilterFacet(
        key: ListFacetKeys.rating,
        label: S.current.Ltf_Facet_Rating,
        icon: Icons.shield_outlined,
        options: [for (final r in sortedRatings) SelectOption(r, _ratingLabel(r))],
        allowExclude: true,
      ),
    if (sortedStudios.isNotEmpty)
      ListFilterFacet(
        key: ListFacetKeys.studio,
        label: S.current.Ltf_Facet_Studio,
        icon: Icons.movie_creation_outlined,
        options: [for (final s in sortedStudios) SelectOption(s, s)],
        allowExclude: true,
        picker: true,
      ),
    if (sortedAuthors.isNotEmpty)
      ListFilterFacet(
        key: ListFacetKeys.author,
        label: S.current.Ltf_Facet_Author,
        icon: Icons.person_outline_rounded,
        options: [for (final a in sortedAuthors) SelectOption(a, a)],
        allowExclude: true,
        picker: true,
      ),
    ListFilterFacet(
      key: ListFacetKeys.repeating,
      label: isAnime ? S.current.Edit_Rewatching : S.current.Edit_Rereading,
      icon: Icons.replay_rounded,
      options: [
        SelectOption('yes', isAnime ? S.current.Edit_Rewatching : S.current.Edit_Rereading)
      ],
      allowExclude: true,
    ),
    if (isAnime)
      ListFilterFacet(
        key: ListFacetKeys.unseen,
        label: S.current.UserList_Facet_Unseen,
        icon: Icons.fiber_new_rounded,
        options: [SelectOption('yes', S.current.UserList_Has_Unseen)],
        allowExclude: true,
      ),
    if (isAnime && DubInfo.instance.enabled)
      ListFilterFacet(
        key: ListFacetKeys.dub,
        label: S.current.UserList_Facet_Dub,
        icon: Icons.record_voice_over_outlined,
        options: [
          SelectOption(DubStatus.dubbed.name, S.current.Dub_Status_Full),
          SelectOption(DubStatus.partial.name, S.current.Dub_Status_Partial),
        ],
        allowExclude: true,
      ),
  ];
}

/// Values of [facet] that [e] has.
Set<String> _valuesOf(ListEntryView e, String facet, DateTime now) => switch (facet) {
      ListFacetKeys.media => {e.mediaType ?? 'unknown'},
      ListFacetKeys.release => {e.releaseState.name},
      ListFacetKeys.genre => e.genres.toSet(),
      ListFacetKeys.priority => {'${e.priority}'},
      ListFacetKeys.score => {_scoreBucketOf(e.score)},
      ListFacetKeys.source => _sourceOf(e) == null ? const {} : {_sourceOf(e)!},
      ListFacetKeys.repeating => e.repeating ? const {'yes'} : const {},
      ListFacetKeys.unseen => e.unseenCount(now) > 0 ? const {'yes'} : const {},
      ListFacetKeys.season => {
          if (_seasonNameOf(e) case final s?) s,
          if (_legacySeasonKey(e) case final legacy?) legacy,
        },
      ListFacetKeys.studio => e.studios.toSet(),
      ListFacetKeys.author => e.authors.toSet(),
      ListFacetKeys.rating => _ratingOf(e) == null ? const {} : {_ratingOf(e)!},
      ListFacetKeys.dub => switch (DubInfo.instance.statusOf(e.malId)) {
          DubStatus.none => const {},
          final status => {status.name},
        },
      _ => const {},
    };

num? _rangeValueOf(ListEntryView e, String facet) => switch (facet) {
      ListFacetKeys.year => _yearOf(e),
      ListFacetKeys.episodes => e.total > 0 ? e.total : null,
      ListFacetKeys.episodeLength =>
        e.episodeSeconds > 0 ? (e.episodeSeconds / 60).round() : null,
      ListFacetKeys.score => e.meanScore ?? (e.score > 0 ? e.score.toDouble() : null),
      _ => null,
    };

/// Facets whose values are ANDed (all of them must match).
const Set<String> _matchAllFacets = {ListFacetKeys.genre};

/// True when [e] matches the [query] text (any of its titles).
bool matchesQuery(ListEntryView e, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  if (e.title.toLowerCase().contains(q)) return true;
  for (final t in e.otherTitles) {
    if (t.toLowerCase().contains(q)) return true;
  }
  return false;
}

/// Entries matching [filter] and [query].
List<ListEntryView> filterEntries(
  List<ListEntryView> entries,
  ListFilter filter, {
  String query = '',
  DateTime? now,
}) {
  filter = activeListFilter(filter);
  if (filter.isEmpty && query.trim().isEmpty) return entries;
  final at = now ?? DateTime.now();
  return [
    for (final e in entries)
      if (matchesQuery(e, query) && _matchesFilter(e, filter, at)) e,
  ];
}

/// The part of [filter] that applies right now: without the dub facet while the dub setting
/// is off, so a dub filter saved earlier never empties a list (or counts in its badge) once
/// the sheet no longer shows it.
ListFilter activeListFilter(ListFilter filter) =>
    DubInfo.instance.enabled ? filter : filter.clearFacet(ListFacetKeys.dub);

bool _matchesFilter(ListEntryView e, ListFilter filter, DateTime now) {
  for (final entry in filter.included.entries) {
    if (entry.value.isEmpty) continue;
    final values = _valuesOf(e, entry.key, now);
    final ok = _matchAllFacets.contains(entry.key)
        ? values.containsAll(entry.value)
        : entry.value.any(values.contains);
    if (!ok) return false;
  }
  for (final entry in filter.excluded.entries) {
    if (entry.value.isEmpty) continue;
    final values = _valuesOf(e, entry.key, now);
    if (entry.value.any(values.contains)) return false;
  }
  for (final entry in filter.ranges.entries) {
    if (entry.value.isEmpty) continue;
    if (!entry.value.matches(_rangeValueOf(e, entry.key))) return false;
  }
  return true;
}

Comparable<dynamic>? _sortValue(ListEntryView e, String key, DateTime now) => switch (key) {
      ListSortKeys.updated => e.updatedAt?.millisecondsSinceEpoch,
      ListSortKeys.score => e.score == 0 ? null : e.score,
      ListSortKeys.title => e.title.toLowerCase(),
      ListSortKeys.releaseStart => _dateKey(e.releaseStart),
      ListSortKeys.releaseEnd => _dateKey(e.releaseEnd),
      ListSortKeys.progress => e.progress,
      ListSortKeys.mean => e.meanScore,
      ListSortKeys.members => e.members,
      ListSortKeys.scorers => e.scoringUsers,
      // A smaller rank is more popular: "descending" lists the most popular first.
      ListSortKeys.popularity => e.popularity == null || e.popularity == 0 ? null : -e.popularity!,
      ListSortKeys.total => e.total == 0 ? null : e.total,
      ListSortKeys.priority => e.priority,
      ListSortKeys.listStart => _dateKey(e.listStartDate),
      ListSortKeys.nextAiring => e.upcomingAiring(now)?.millisecondsSinceEpoch,
      ListSortKeys.unseen => e.unseenCount(now),
      _ => null,
    };

/// `2024-03` → `2024-03-00`, so partial dates sort before full ones of the same month.
String? _dateKey(String? date) {
  if (date == null || date.isEmpty) return null;
  final parts = date.split('-');
  while (parts.length < 3) {
    parts.add('00');
  }
  return parts.take(3).map((p) => p.padLeft(2, '0')).join('-');
}

/// [entries] sorted by [key] in [direction]; entries without a value go last
/// whatever the direction, ties keep the title order.
List<ListEntryView> sortEntries(
  List<ListEntryView> entries,
  String key,
  SortDirection direction, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final keyed = [
    for (var i = 0; i < entries.length; i++) (entries[i], _sortValue(entries[i], key, at), i),
  ];
  final asc = direction == SortDirection.ascending;
  keyed.sort((a, b) {
    final va = a.$2;
    final vb = b.$2;
    if (va == null && vb == null) return a.$3.compareTo(b.$3);
    if (va == null) return 1;
    if (vb == null) return -1;
    final c = va.compareTo(vb);
    if (c != 0) return asc ? c : -c;
    if (key != ListSortKeys.title) {
      final t = a.$1.title.toLowerCase().compareTo(b.$1.title.toLowerCase());
      if (t != 0) return t;
    }
    return a.$3.compareTo(b.$3);
  });
  return [for (final k in keyed) k.$1];
}

/// Time already watched of [e], rewatches included: the current [ListEntryView.progress], plus
/// one full run per completed rewatch ([ListEntryView.timesRewatched]) and, while a rewatch is
/// in progress ([ListEntryView.repeating]), the first full run its progress restarted from.
/// The extra runs need a known episode total. Null when the length is unknown.
Duration? timeWatchedWithRewatches(ListEntryView e) {
  final base = e.timeWatched;
  if (base == null) return null;
  if (e.total <= 0) return base;
  final runs = (e.timesRewatched > 0 ? e.timesRewatched : 0) + (e.repeating ? 1 : 0);
  return base + Duration(seconds: runs * e.total * e.episodeSeconds);
}

/// The time line of a list tab ("Time left: 41 d 3 h"), with rewatches counted in the time
/// watched ([timeWatchedWithRewatches]); the time left is unchanged. The tabs of titles still
/// to watch (watching, on hold, plan to watch) show the time left, the others and "All" the
/// time watched. Null for manga, or when no entry has a known length. The total is partial
/// ("+") while more entries are to load or when a title to watch has no known episode total.
ListTimeSummary? listTimeSummary(
  Iterable<ListEntryView> entries,
  ListEntryStatus? status, {
  bool partial = false,
}) {
  final kind = switch (status) {
    ListEntryStatus.current || ListEntryStatus.onHold || ListEntryStatus.planned =>
      ListTimeKind.left,
    _ => ListTimeKind.watched,
  };
  var seconds = 0;
  var unknown = false;
  for (final e in entries) {
    final d = kind == ListTimeKind.left ? e.timeLeft : timeWatchedWithRewatches(e);
    if (d != null) seconds += d.inSeconds;
    // An airing show without an episode total: what is known is counted, the total gets "+".
    if (kind == ListTimeKind.left && e.hasUnknownTimeLeft) unknown = true;
  }
  if (seconds <= 0) return null;
  return ListTimeSummary(kind, Duration(seconds: seconds), partial: partial || unknown);
}
