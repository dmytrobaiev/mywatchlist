import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_actions.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_people_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart';

/// A date AniList may know in part: "Jan 5, 1999", "Jan 5" or "1999".
String formatAnilistFuzzyDate(AnilistFuzzyDate date) {
  final locale = Intl.getCurrentLocale();
  final year = date.year, month = date.month, day = date.day;
  if (month != null && day != null) {
    // 2000 is a leap year, so February 29 formats.
    return year != null
        ? DateFormat.yMMMd(locale).format(DateTime(year, month, day))
        : DateFormat.MMMd(locale).format(DateTime(2000, month, day));
  }
  if (month != null && year != null) return DateFormat.yMMM(locale).format(DateTime(year, month));
  if (month != null) return DateFormat.MMMM(locale).format(DateTime(2000, month));
  return year?.toString() ?? '';
}

/// The label of a `CharacterRole` (`MAIN`, `SUPPORTING`, `BACKGROUND`).
String? anilistRoleLabel(String? role) {
  final s = S.current;
  switch (role) {
    case 'MAIN':
      return s.Alp_Role_Main;
    case 'SUPPORTING':
      return s.Alp_Role_Supporting;
    case 'BACKGROUND':
      return s.Alp_Role_Background;
  }
  return null;
}

/// A voice actor's language (`languageV2`, e.g. `Japanese`) in the app's language; an
/// unknown one as AniList names it.
String anilistLanguageLabel(String language) {
  final s = S.current;
  switch (language.toUpperCase()) {
    case 'JAPANESE':
      return s.Alp_Lang_Japanese;
    case 'ENGLISH':
      return s.Alp_Lang_English;
    case 'KOREAN':
      return s.Alp_Lang_Korean;
    case 'FRENCH':
      return s.Alp_Lang_French;
    case 'GERMAN':
      return s.Alp_Lang_German;
    case 'ITALIAN':
      return s.Alp_Lang_Italian;
    case 'SPANISH':
      return s.Alp_Lang_Spanish;
    case 'PORTUGUESE':
      return s.Alp_Lang_Portuguese;
    case 'HEBREW':
      return s.Alp_Lang_Hebrew;
    case 'HUNGARIAN':
      return s.Alp_Lang_Hungarian;
  }
  return language;
}

String anilistPeopleSortLabel(AnilistPeopleSort sort) {
  final s = S.current;
  switch (sort) {
    case AnilistPeopleSort.popularity:
      return s.Alp_Sort_Popularity;
    case AnilistPeopleSort.startDate:
      return s.Alp_Sort_Start_Date;
    case AnilistPeopleSort.oldest:
      return S.current.Skpe_Sort_Oldest;
    case AnilistPeopleSort.score:
      return s.Alp_Sort_Score;
    case AnilistPeopleSort.favourites:
      return s.Alpe_Sort_Favourites;
    case AnilistPeopleSort.title:
      return s.Skpe_Sort_Title;
  }
}

/// A title format such as `TV_SHORT` as "TV Short".
String anilistFormatLabel(String format) => format
    .split('_')
    .map((w) => w.length <= 3 ? w : '${w[0]}${w.substring(1).toLowerCase()}')
    .join(' ');

/// Adds the item to the favourites or removes it; true when AniList took it. Without an
/// account it offers to sign in; a failure shows its message in a snackbar.
Future<bool> toggleAnilistPersonFavourite(
  BuildContext context,
  AnilistPeopleService service,
  AnilistFavouriteKind kind,
  int id,
) async {
  final done = await runAnilistWrite<bool>(
    context,
    () async {
      await service.toggleFavourite(kind, id);
      return true;
    },
    service: AnilistSocialService(signedIn: service.signedIn),
  );
  return done ?? false;
}

/// The heart of a page's app bar.
class AnilistFavouriteAction extends StatelessWidget {
  const AnilistFavouriteAction({super.key, required this.isFavourite, required this.onPressed});

  final bool isFavourite;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return IconButton(
      tooltip: isFavourite ? s.Alp_Remove_Favourite : s.Alp_Add_Favourite,
      icon: Icon(isFavourite ? Icons.favorite : Icons.favorite_border),
      color: isFavourite ? Theme.of(context).colorScheme.error : null,
      onPressed: onPressed,
    );
  }
}
