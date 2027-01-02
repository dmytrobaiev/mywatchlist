import 'package:flutter/foundation.dart';
import 'package:mywatchlist/generated/l10n.dart';

/// An anime season of AnimeThemes: `WINTER` (January to March), `SPRING`, `SUMMER`, `FALL`.
@immutable
class MusicSeasonId {
  const MusicSeasonId(this.year, this.season);

  final int year;
  final String season;

  /// The AnimeThemes seasons, in the order of the year.
  static const List<String> all = ['WINTER', 'SPRING', 'SUMMER', 'FALL'];

  /// The first year AnimeThemes has songs for.
  static const int firstYear = 1963;

  /// The season [now] falls in.
  factory MusicSeasonId.of(DateTime now) => MusicSeasonId(now.year, all[(now.month - 1) ~/ 3]);

  /// The season before this one (Fall 2022 is before Winter 2023).
  MusicSeasonId get previous {
    final i = all.indexOf(season);
    return i <= 0 ? MusicSeasonId(year - 1, all.last) : MusicSeasonId(year, all[i - 1]);
  }

  /// This season and the [count] - 1 seasons before it, newest first.
  List<MusicSeasonId> lastSeasons(int count) {
    final out = <MusicSeasonId>[this];
    while (out.length < count) {
      out.add(out.last.previous);
    }
    return out;
  }

  /// "Fall 2022".
  String get label => '${seasonName(season)} $year';

  /// The years a picker offers: next year down to [firstYear].
  static List<int> years(DateTime now) => [for (var y = now.year + 1; y >= firstYear; y--) y];

  /// The season's name in the app's language.
  static String seasonName(String season) => switch (season) {
        'WINTER' => S.current.Rg_Season_Winter,
        'SPRING' => S.current.Rg_Season_Spring,
        'SUMMER' => S.current.Rg_Season_Summer,
        'FALL' => S.current.Rg_Season_Fall,
        _ => season,
      };

  @override
  bool operator ==(Object other) => other is MusicSeasonId && other.year == year && other.season == season;

  @override
  int get hashCode => Object.hash(year, season);

  @override
  String toString() => '$season $year';
}

/// "TV", "TV Short", "Movie"… from AnimeThemes' `TV_SHORT`, `MOVIE`.
String musicFormatLabel(String? format) {
  if (format == null || format.isEmpty) return '';
  if (format == 'TV' || format == 'OVA' || format == 'ONA') return format;
  return format
      .split('_')
      .map((w) => w == 'TV' ? w : '${w[0]}${w.substring(1).toLowerCase()}')
      .join(' ');
}
