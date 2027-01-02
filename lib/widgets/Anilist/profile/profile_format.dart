import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart'
    show anilistMediaType;
import 'package:mywatchlist/widgets/user/list/list_query.dart' show mediaTypeLabel;

/// Number formatting and labels of the AniList profile, in the app language.

/// [value] with the locale's grouping and decimal separator, and exactly [digits] decimals.
String anilistNumber(num value, {int digits = 0}) {
  final format = NumberFormat.decimalPattern()
    ..minimumFractionDigits = digits
    ..maximumFractionDigits = digits;
  return format.format(value);
}

/// A mean score (two decimals, 0-10), or a dash when there is none.
String anilistMean(double? mean) =>
    (mean ?? 0) > 0 ? anilistNumber(mean!, digits: 2) : S.current.Pp_No_Value;

/// The five status labels of the charts, in the order of `AnilistListStats.statusCounts`.
List<String> anilistStatusLabels(String category, S s) => [
      category == 'manga' ? s.Prof_Status_Reading : s.Prof_Status_Watching,
      s.Prof_Status_Completed,
      s.Prof_Status_On_Hold,
      s.Prof_Status_Dropped,
      category == 'manga' ? s.Prof_Status_Plan_Read : s.Prof_Status_Plan_Watch,
    ];

/// An AniList `MediaFormat` (`TV`, `ONE_SHOT`…) in the app language.
String anilistFormatLabel(String format) =>
    mediaTypeLabel((anilistMediaType(format) ?? format).toLowerCase());

/// An AniList country code (`JP`, `KR`, `CN`, `TW`) as its name in the app language.
String anilistCountryLabel(String code) {
  final s = S.current;
  return switch (code.toUpperCase()) {
    'JP' => s.Alpr_Country_Japan,
    'KR' => s.Alpr_Country_Korea,
    'CN' => s.Alpr_Country_China,
    'TW' => s.Alpr_Country_Taiwan,
    _ => code,
  };
}

/// Minutes watched as "12 d 4 h" style text: days when there are any, else hours.
String anilistWatchTime(int minutes) {
  final s = S.current;
  final days = minutes / 1440;
  if (days >= 1) return s.Prof_Days_Count(anilistNumber(days, digits: 1));
  return s.Alpp_Hours(anilistNumber((minutes / 60).round()));
}
