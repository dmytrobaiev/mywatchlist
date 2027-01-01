import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';

/// Words and numbers of the Kitsu title page beyond [KitsuMediaFormat].
abstract final class KitsuDetailFormat {
  /// "3d 4h", "5h 12m", "8m" until [at]; null once it is past.
  static String? countdown(DateTime at, {required DateTime now}) {
    final left = at.difference(now);
    if (left.isNegative) return null;
    final s = S.current;
    final days = left.inDays;
    final hours = left.inHours % 24;
    final minutes = left.inMinutes % 60;
    if (days > 0) return hours > 0 ? '${s.Dh_Time_Days(days)} ${s.Dh_Time_Hours(hours)}' : s.Dh_Time_Days(days);
    if (left.inHours > 0) {
      return minutes > 0 ? '${s.Dh_Time_Hours(hours)} ${s.Dh_Time_Minutes(minutes)}' : s.Dh_Time_Hours(hours);
    }
    return s.Dh_Time_Minutes(minutes < 1 ? 1 : minutes);
  }

  /// Kitsu's lengths are in seconds (`episodeLength`, `totalLength`, an episode's `length`):
  /// "24 min", "2 h 5 min"; null when unknown.
  static String? length(int? seconds) {
    if (seconds == null || seconds <= 0) return null;
    final minutes = (seconds / 60).round();
    return KitsuMediaFormat.minutes(minutes < 1 ? 1 : minutes);
  }

  /// The whole length: Kitsu's `totalLength`, else episodes × episode length.
  static String? totalLength(KitsuMediaDetail d) {
    final total = d.totalLength;
    if (total != null && total > 0) return length(total);
    final n = d.episodeCount, each = d.episodeLength;
    if (n == null || each == null || n <= 1 || each <= 0) return null;
    return length(n * each);
  }

  /// "Fri, Jan 3, 2025" (and the time for one still to come) in the app's language.
  static String day(DateTime at, {bool withTime = false}) {
    final locale = Intl.getCurrentLocale();
    final local = at.toLocal();
    final text = DateFormat.yMMMEd(locale).format(local);
    return withTime ? '$text · ${DateFormat.Hm(locale).format(local)}' : text;
  }

  /// "1,234" in the app's language.
  static String number(int n) => NumberFormat.decimalPattern(Intl.getCurrentLocale()).format(n);

  /// "12K".
  static String compact(int n) => NumberFormat.compact(locale: Intl.getCurrentLocale()).format(n);

  /// A voice actor's language from Kitsu's locale (`ja_jp`, `en`, `pt_br`…), in the app's
  /// language when it knows it, else as Kitsu wrote it.
  static String language(String? locale) {
    if (locale == null || locale.isEmpty) return '';
    final s = S.current;
    return switch (locale.toLowerCase().split(RegExp('[_-]')).first) {
      'ja' => s.Alp_Lang_Japanese,
      'en' => s.Alp_Lang_English,
      'ko' => s.Alp_Lang_Korean,
      'fr' => s.Alp_Lang_French,
      'de' => s.Alp_Lang_German,
      'it' => s.Alp_Lang_Italian,
      'es' => s.Alp_Lang_Spanish,
      'pt' => s.Alp_Lang_Portuguese,
      'he' => s.Alp_Lang_Hebrew,
      'hu' => s.Alp_Lang_Hungarian,
      _ => locale,
    };
  }

  /// `Episode 3` with its own title when Kitsu has one.
  static String unitHeading(KitsuMediaKind kind, KitsuUnit u) {
    final name = u.title;
    return name == null || name.isEmpty ? KitsuMediaFormat.unitName(kind, u.number) : '${u.number}. $name';
  }

  /// Kitsu's web page of episode or chapter [number] of the title [slug].
  static String unitUrl(KitsuMediaKind kind, String slug, int number) =>
      'https://kitsu.app/${kind.path}/$slug/${kind == KitsuMediaKind.anime ? 'episodes' : 'chapters'}/$number';
}
