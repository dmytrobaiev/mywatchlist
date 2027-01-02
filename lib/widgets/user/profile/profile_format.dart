import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart' show mediaTypeLabel, sourceLabel;

/// Number formatting and labels of the profile screens, in the app language (`S.load` sets
/// `Intl.defaultLocale`, so 8.9 reads "8,90" in French and 1234 "1 234").

/// [value] with the locale's grouping and decimal separator, and exactly [digits] decimals.
String profileNumber(num value, {int digits = 0}) {
  final format = NumberFormat.decimalPattern()
    ..minimumFractionDigits = digits
    ..maximumFractionDigits = digits;
  return format.format(value);
}

/// A mean score (two decimals), or a dash when there is none.
String profileMean(double? mean) =>
    (mean ?? 0) > 0 ? profileNumber(mean!, digits: 2) : S.current.Pp_No_Value;

/// MyAnimeList's gender ("Male", "Female", "Non-Binary") in the app language; any other
/// value is shown as MAL gives it.
String profileGenderLabel(String gender) =>
    switch (gender.trim().toLowerCase().replaceAll(RegExp(r'[\s_-]'), '')) {
      'male' => S.current.Pp_Gender_Male,
      'female' => S.current.Pp_Gender_Female,
      'nonbinary' => S.current.Pp_Gender_Non_Binary,
      _ => gender,
    };

/// A media type of a list row (`tv`, `light_novel`…), translated.
String profileMediaTypeLabel(String type) => mediaTypeLabel(type.toLowerCase());

/// An anime source (`light_novel`, `4_koma_manga`…), translated.
String profileSourceLabel(String source) => sourceLabel(source.toLowerCase());
