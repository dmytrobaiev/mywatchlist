import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart' show KitsuHttpError, KitsuRateLimited, KitsuSessionExpired;
import 'package:mywatchlist/services/api/Kitsu/kitsu_people_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The orders of the title lists of the people pages (Kitsu sorts none of them: they are
/// sorted in the app).
enum KitsuPeopleSort { newest, oldest, title, score, popularity }

/// Whether [sort] orders by date (the company page groups its titles by year then).
bool kitsuSortByDate(KitsuPeopleSort sort) => sort == KitsuPeopleSort.newest || sort == KitsuPeopleSort.oldest;

String kitsuPeopleSortLabel(KitsuPeopleSort sort) {
  final s = S.current;
  return switch (sort) {
    KitsuPeopleSort.newest => s.Kpe_Sort_Newest,
    KitsuPeopleSort.oldest => s.Kpe_Sort_Oldest,
    KitsuPeopleSort.title => s.Kpe_Sort_Title,
    KitsuPeopleSort.score => s.Kpe_Sort_Score,
    KitsuPeopleSort.popularity => s.Kpe_Sort_Popularity,
  };
}

/// [items] ordered by [sort] ([media] gives each one's title); the input is not changed.
List<T> kitsuSortPeopleMedia<T>(List<T> items, KitsuPeopleSort sort, KitsuPeopleMedia Function(T) media) {
  int date(T a, T b) {
    final x = media(a).startDate, y = media(b).startDate;
    // Titles without a date (not announced yet) come first among the newest, last among the oldest.
    if (x == null || y == null) return x == y ? 0 : (x == null ? -1 : 1);
    return y.compareTo(x);
  }

  int title(T a, T b) => media(a).title.toLowerCase().compareTo(media(b).title.toLowerCase());
  final out = [...items];
  switch (sort) {
    case KitsuPeopleSort.newest:
      out.sort(date);
    case KitsuPeopleSort.oldest:
      out.sort((a, b) => -date(a, b));
    case KitsuPeopleSort.title:
      out.sort(title);
    case KitsuPeopleSort.score:
      out.sort((a, b) => (media(b).score ?? -1).compareTo(media(a).score ?? -1));
    case KitsuPeopleSort.popularity:
      out.sort((a, b) => (media(b).members ?? -1).compareTo(media(a).members ?? -1));
  }
  return out;
}

/// The label of a `CharacterRoleEnum` (`MAIN`, `RECURRING`, `BACKGROUND`, `CAMEO`).
String? kitsuRoleLabel(String? role) {
  final s = S.current;
  return switch (role?.toUpperCase()) {
    'MAIN' => s.Kpe_Role_Main,
    'RECURRING' => s.Kpe_Role_Recurring,
    'BACKGROUND' => s.Kpe_Role_Background,
    'CAMEO' => s.Kpe_Role_Cameo,
    _ => null,
  };
}

/// The label of a company role (`studio`, `producer`, `licensor`, `serialization`).
String kitsuCompanyRoleLabel(String role) {
  final s = S.current;
  return switch (role.toLowerCase()) {
    'studio' => s.Kpe_Studio,
    'producer' => s.Kpe_Producer,
    'licensor' => s.Kpe_Licensor,
    'serialization' => s.Kpe_Serialization,
    _ => role,
  };
}

/// A Kitsu locale (`ja_jp`, `en`, `pt_br`) as a language in the app's language; an unknown one
/// as Kitsu writes it.
String kitsuLocaleLabel(String locale) {
  final s = S.current;
  final lang = locale.toLowerCase().split(RegExp('[_-]')).first;
  return switch (lang) {
    'ja' => s.Kpe_Lang_Japanese,
    'en' => s.Kpe_Lang_English,
    'ko' => s.Kpe_Lang_Korean,
    'fr' => s.Kpe_Lang_French,
    'de' => s.Kpe_Lang_German,
    'it' => s.Kpe_Lang_Italian,
    'es' => s.Kpe_Lang_Spanish,
    'pt' => s.Kpe_Lang_Portuguese,
    'he' => s.Kpe_Lang_Hebrew,
    'hu' => s.Kpe_Lang_Hungarian,
    'zh' => s.Kpe_Lang_Chinese,
    'ru' => s.Kpe_Lang_Russian,
    _ => locale,
  };
}

/// A Kitsu subtype (`TV`, `movie`, `ONA`, `manga`, `one_shot`) as a label ("TV", "Movie", "One Shot").
String kitsuSubtypeLabel(String subtype) => subtype
    .split('_')
    .map((w) => w.length <= 3 ? w.toUpperCase() : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
    .join(' ');

/// "TV · 1998" of a title.
String kitsuPeopleMediaMeta(KitsuPeopleMedia media) => [
      if (media.subtype != null) kitsuSubtypeLabel(media.subtype!),
      if (media.year != null) '${media.year}',
    ].join(' · ');

/// A `YYYY-MM-DD` date in the app's language ("Sep 3, 1985").
String kitsuFormatDate(DateTime date) => DateFormat.yMMMd(Intl.getCurrentLocale()).format(date);

/// Full years from [from] to [to].
int kitsuYearsBetween(DateTime from, DateTime to) {
  var age = to.year - from.year;
  if (to.month < from.month || (to.month == from.month && to.day < from.day)) age--;
  return age;
}

/// What a failed read shows.
String kitsuPeopleErrorText(Object error) {
  final s = S.current;
  if (error is KitsuSessionExpired) return s.Kitsu_Session_Expired;
  if (error is KitsuHttpError && error.statusCode == 404) return s.Kpe_Not_Found;
  if (error is KitsuRateLimited) return s.Kpe_Rate_Limited;
  return s.Kpe_Error;
}

/// The grid / list choice of the people pages' title lists, kept across pages and launches.
class KitsuPeoplePrefs {
  KitsuPeoplePrefs._();

  static const String key = 'kitsu_person_titles_grid';

  /// The last known choice (grid by default, like MyAnimeList's person page).
  static bool grid = true;
  static bool _loaded = false;

  static Future<bool> load() async {
    if (_loaded) return grid;
    try {
      grid = (await SharedPreferences.getInstance()).getBool(key) ?? grid;
    } catch (_) {}
    _loaded = true;
    return grid;
  }

  static Future<void> save(bool value) async {
    grid = value;
    _loaded = true;
    try {
      await (await SharedPreferences.getInstance()).setBool(key, value);
    } catch (_) {}
  }
}

/// Adds the item to the user's favourites or removes it; the new favourite id, or
/// [favouriteId] unchanged when Kitsu refused (a snackbar says so).
Future<String?> toggleKitsuPeopleFavourite(
  BuildContext context,
  KitsuPeopleService service,
  KitsuFavouriteKind kind,
  String itemId,
  String? favouriteId,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    return await service.toggleFavourite(kind, itemId, favouriteId);
  } catch (e) {
    messenger?.showSnackBar(SnackBar(
      content: Text(e is KitsuSessionExpired ? S.current.Kitsu_Session_Expired : S.current.Kpe_Favourite_Failed),
    ));
    return favouriteId;
  }
}

/// The heart of a page's app bar.
class KitsuFavouriteAction extends StatelessWidget {
  const KitsuFavouriteAction({super.key, required this.isFavourite, required this.onPressed, this.busy = false});

  final bool isFavourite;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return IconButton(
      tooltip: isFavourite ? s.Kpe_Remove_Favourite : s.Kpe_Add_Favourite,
      icon: Icon(isFavourite ? Icons.favorite : Icons.favorite_border),
      color: isFavourite ? Theme.of(context).colorScheme.error : null,
      onPressed: busy ? null : onPressed,
    );
  }
}
