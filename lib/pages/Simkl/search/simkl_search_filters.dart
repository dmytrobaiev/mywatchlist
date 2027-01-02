import 'package:flutter/foundation.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_feeds.dart' show SimklFeedLabels;

/// Status of a search answer (`status` of `GET /search/{type}`).
enum SimklSearchStatus {
  airing('airing'),
  ended('ended'),
  upcoming('tba');

  const SimklSearchStatus(this.api);
  final String api;

  String get label => switch (this) {
        airing => S.current.Srch_Status_Airing,
        ended => S.current.Srch_Status_Finished,
        upcoming => S.current.Srch_Status_Upcoming,
      };
}

/// One filter of the Simkl search, in the order the filter sheet lists them.
///
/// Simkl's search takes a text only (`q`): the fields its answers carry (format, status, year,
/// ratings) are filtered here, on the page that came back. Without a text, the search browses
/// the catalogue through the genre API, which takes a genre, the anime format, the year, the
/// order, and for shows their type, country and network.
enum SimklFilterField { sort, genre, format, tvType, country, network, year, status, minScore }

/// Show types of the genre browse (`/tv/genres/{genre}/{type}/...`).
const List<String> simklTvTypes = ['all', 'tv-shows', 'entertainment', 'documentaries', 'animation-filter'];

/// Show countries the genre browse filters on (checked on 2026-12-31).
const List<String> simklTvCountries = ['all', 'us', 'uk', 'ca', 'kr', 'jp'];

/// Networks the genre browse filters on (checked on 2026-12-31), with their brand names.
const Map<String, String> simklTvNetworks = {
  'netflix': 'Netflix',
  'disney': 'Disney+',
  'appletv': 'Apple TV+',
  'hbo': 'HBO',
  'peacock': 'Peacock',
  'showtime': 'Showtime',
  'abc': 'ABC',
  'cbs': 'CBS',
  'nbc': 'NBC',
  'fox': 'FOX',
  'cw': 'The CW',
};

/// The years the filter offers: this year, the nine before it, then the decades.
List<String> simklYearOptions([DateTime? now]) {
  final year = (now ?? DateTime.now()).year;
  return [
    'all',
    'this-year',
    for (var y = year - 1; y > year - 10; y--) '$y',
    for (var d = year ~/ 10 * 10; d >= 1960; d -= 10) '${d}s',
  ];
}

/// Minimum ratings the filter offers.
const List<double> simklMinScores = [6, 7, 8, 9];

/// The filters of the Simkl search: the catalogue ([kind], null = all three) and the rest.
@immutable
class SimklSearchFilters {
  final SimklKind? kind;
  final String genre;
  final SimklFormat format;
  final String year;

  /// Order of the browse; null keeps Simkl's (popular this month).
  final SimklGenreSort? sort;
  final SimklSearchStatus? status;

  /// 0 = any rating.
  final double minScore;
  final String tvType;
  final String country;
  final String network;

  const SimklSearchFilters({
    this.kind,
    this.genre = 'all',
    this.format = SimklFormat.all,
    this.year = 'all',
    this.sort,
    this.status,
    this.minScore = 0,
    this.tvType = 'all',
    this.country = 'all',
    this.network = 'all',
  });

  static const SimklSearchFilters empty = SimklSearchFilters();

  /// Whether [field] means something for this catalogue, for a text search ([searching]) or a
  /// browse.
  bool applies(SimklFilterField field, {required bool searching}) => switch (field) {
        SimklFilterField.sort => !searching,
        SimklFilterField.genre => kind != null && !searching,
        SimklFilterField.format => kind == SimklKind.anime,
        SimklFilterField.tvType || SimklFilterField.country || SimklFilterField.network =>
          kind == SimklKind.tv && !searching,
        SimklFilterField.year || SimklFilterField.minScore => true,
        SimklFilterField.status => searching,
      };

  bool isSet(SimklFilterField field) => switch (field) {
        SimklFilterField.sort => sort != null,
        SimklFilterField.genre => genre != 'all',
        SimklFilterField.format => format != SimklFormat.all,
        SimklFilterField.tvType => tvType != 'all',
        SimklFilterField.country => country != 'all',
        SimklFilterField.network => network != 'all',
        SimklFilterField.year => year != 'all',
        SimklFilterField.status => status != null,
        SimklFilterField.minScore => minScore > 0,
      };

  /// The filters set that apply (the badge of the filter button, the chips under the bar).
  List<SimklFilterField> active({required bool searching}) => [
        for (final f in SimklFilterField.values)
          if (isSet(f) && applies(f, searching: searching)) f,
      ];

  int activeCount({required bool searching}) => active(searching: searching).length;

  /// Any filter set, whether it applies now or not.
  bool get isEmpty => !SimklFilterField.values.any(isSet);

  SimklSearchFilters clear(SimklFilterField field) => switch (field) {
        SimklFilterField.sort => _with(clearSort: true),
        SimklFilterField.genre => copyWith(genre: 'all'),
        SimklFilterField.format => copyWith(format: SimklFormat.all),
        SimklFilterField.tvType => copyWith(tvType: 'all'),
        SimklFilterField.country => copyWith(country: 'all'),
        SimklFilterField.network => copyWith(network: 'all'),
        SimklFilterField.year => copyWith(year: 'all'),
        SimklFilterField.status => _with(clearStatus: true),
        SimklFilterField.minScore => copyWith(minScore: 0),
      };

  /// Every filter cleared, the catalogue kept.
  SimklSearchFilters get reset => SimklSearchFilters(kind: kind);

  /// The same filters in [next]: the values of another catalogue (genre, format, show filters)
  /// are dropped.
  SimklSearchFilters forKind(SimklKind? next) {
    if (next == kind) return this;
    return SimklSearchFilters(
      kind: next,
      genre: next != null && simklGenresOf(next).contains(genre) ? genre : 'all',
      format: next == SimklKind.anime ? format : SimklFormat.all,
      year: year,
      sort: sort,
      status: status,
      minScore: minScore,
      tvType: next == SimklKind.tv ? tvType : 'all',
      country: next == SimklKind.tv ? country : 'all',
      network: next == SimklKind.tv ? network : 'all',
    );
  }

  SimklSearchFilters copyWith({
    String? genre,
    SimklFormat? format,
    String? year,
    SimklGenreSort? sort,
    SimklSearchStatus? status,
    double? minScore,
    String? tvType,
    String? country,
    String? network,
  }) =>
      SimklSearchFilters(
        kind: kind,
        genre: genre ?? this.genre,
        format: format ?? this.format,
        year: year ?? this.year,
        sort: sort ?? this.sort,
        status: status ?? this.status,
        minScore: minScore ?? this.minScore,
        tvType: tvType ?? this.tvType,
        country: country ?? this.country,
        network: network ?? this.network,
      );

  SimklSearchFilters _with({bool clearSort = false, bool clearStatus = false}) => SimklSearchFilters(
        kind: kind,
        genre: genre,
        format: format,
        year: year,
        sort: clearSort ? null : sort,
        status: clearStatus ? null : status,
        minScore: minScore,
        tvType: tvType,
        country: country,
        network: network,
      );

  /// Whether [hit] passes the filters Simkl's answers let the app check ([searching]: a text
  /// search, whose answers carry the status; a browse already applied the rest).
  bool matches(SimklSearchHit hit, {required bool searching, DateTime? now}) {
    final media = hit.media;
    if (searching) {
      if (format != SimklFormat.all && media.kind == SimklKind.anime && !_formatMatches(hit.format)) return false;
      if (status != null && hit.status != status!.api) return false;
      if (year != 'all' && !yearMatches(year, media.year, now: now)) return false;
    }
    if (minScore > 0 && (media.rating ?? 0) < minScore) return false;
    return true;
  }

  bool _formatMatches(String? value) => switch (format) {
        SimklFormat.all => true,
        SimklFormat.tv => value == 'tv',
        SimklFormat.movies => value == 'movie' || value == 'movies',
        SimklFormat.ovas => value == 'ova',
        SimklFormat.onas => value == 'ona',
      };

  /// Whether [value] falls in the year option [option] (`this-year`, `2019`, `2010s`).
  static bool yearMatches(String option, int? value, {DateTime? now}) {
    if (option == 'all') return true;
    if (value == null) return false;
    if (option == 'this-year') return value == (now ?? DateTime.now()).year;
    if (option.endsWith('s')) {
      final decade = int.tryParse(option.substring(0, option.length - 1));
      return decade != null && value ~/ 10 * 10 == decade;
    }
    return int.tryParse(option) == value;
  }

  /// One page of [kind]: Simkl's search for a [query], the genre browse without one; the hits
  /// that fail the filters are left out.
  Future<SimklSearchResults> load(
    SimklDiscoverService service, {
    required String query,
    required SimklKind kind,
    int page = 1,
  }) async {
    final scoped = forKind(kind);
    final searching = query.trim().isNotEmpty;
    final SimklSearchResults raw;
    if (searching) {
      raw = await service.searchPage(query, kind: kind, page: page);
    } else {
      final browse = await service.byGenre(
        genre: scoped.genre,
        format: scoped.format,
        sort: scoped.sort ?? SimklGenreSort.popularMonth,
        kind: kind,
        year: scoped.year,
        tvType: scoped.tvType,
        country: scoped.country,
        network: scoped.network,
        page: page,
      );
      raw = SimklSearchResults([for (final m in browse.items) SimklSearchHit.ofMedia(m)], hasMore: browse.hasMore);
    }
    return SimklSearchResults(
      [for (final h in raw.hits) if (scoped.matches(h, searching: searching)) h],
      hasMore: raw.hasMore,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SimklSearchFilters &&
      other.kind == kind &&
      other.genre == genre &&
      other.format == format &&
      other.year == year &&
      other.sort == sort &&
      other.status == status &&
      other.minScore == minScore &&
      other.tvType == tvType &&
      other.country == country &&
      other.network == network;

  @override
  int get hashCode => Object.hash(kind, genre, format, year, sort, status, minScore, tvType, country, network);
}

/// Translated labels of the search filters.
abstract final class SimklFilterLabels {
  static String category(SimklKind? kind) => kind == null ? S.current.Srch_Cat_All : simklKindLabel(kind);

  static String field(SimklFilterField f) => switch (f) {
        SimklFilterField.sort => S.current.Upv2_Filter_Sort_By,
        SimklFilterField.genre => S.current.Srch_F_Genres,
        SimklFilterField.format => S.current.Upv2_Filter_Format,
        SimklFilterField.tvType => S.current.Srch_F_Type,
        SimklFilterField.country => S.current.Sxp_Country,
        SimklFilterField.network => S.current.Sxp_Network,
        SimklFilterField.year => S.current.Srch_Year,
        SimklFilterField.status => S.current.Srch_F_Status,
        SimklFilterField.minScore => S.current.Srch_F_MinScore,
      };

  /// The value of [f] in [filters], "Any" when it is not set.
  static String value(SimklSearchFilters filters, SimklFilterField f) {
    if (!filters.isSet(f)) return S.current.Upv2_Filter_Any;
    return switch (f) {
      SimklFilterField.sort => SimklFeedLabels.sort(filters.sort!),
      SimklFilterField.genre => SimklFeedLabels.genre(filters.genre),
      SimklFilterField.format => SimklFeedLabels.format(filters.format),
      SimklFilterField.tvType => tvType(filters.tvType),
      SimklFilterField.country => country(filters.country),
      SimklFilterField.network => simklTvNetworks[filters.network] ?? filters.network,
      SimklFilterField.year => year(filters.year),
      SimklFilterField.status => filters.status!.label,
      SimklFilterField.minScore => score(filters.minScore),
    };
  }

  static String score(double min) => S.current.Upv2_Filter_Range_From(min.toStringAsFixed(0));

  static String year(String option) {
    if (option == 'all') return S.current.Upv2_Filter_Any;
    if (option == 'this-year') return S.current.Scf_Best_Year;
    if (option.endsWith('s')) return S.current.Sxp_Decade(option.substring(0, option.length - 1));
    return option;
  }

  static String tvType(String slug) => switch (slug) {
        'tv-shows' => S.current.Sxp_Type_Series,
        'entertainment' => S.current.Sxp_Type_Entertainment,
        'documentaries' => S.current.Sxp_Type_Documentaries,
        'animation-filter' => S.current.Skm_Genre_Animation,
        _ => S.current.Upv2_Filter_Any,
      };

  static String country(String code) => switch (code) {
        'us' => S.current.Sxp_Country_Us,
        'uk' => S.current.Sxp_Country_Uk,
        'ca' => S.current.Sxp_Country_Ca,
        'kr' => S.current.Sxp_Country_Kr,
        'jp' => S.current.Sxp_Country_Jp,
        _ => S.current.Upv2_Filter_Any,
      };
}
