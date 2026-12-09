import 'package:flutter/material.dart';
import 'package:mywatchlist/cache/bookmarks.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_character_page.dart'
    show openAnilistCharacter;
import 'package:mywatchlist/pages/Anilist/anilist_staff_page.dart'
    show openAnilistStaff;
import 'package:mywatchlist/screens/MAL/character_screen.dart';
import 'package:mywatchlist/screens/MAL/featured_screen.dart';
import 'package:mywatchlist/screens/MAL/interest_stack_detail_screen.dart';
import 'package:mywatchlist/screens/forum/club_screen.dart';
import 'package:mywatchlist/services/api/MAL/models/club/club_html.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/anime_detailed_html.dart'
    show InterestStack;
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_links.dart'
    show openAnilistTitle;

void _cannotOpen(BuildContext context) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(S.current.Bm_Cannot_Open)));
}

/// Opens the native screen that [bookmark] points to, routed strictly by
/// `bookmark.tracker`:
/// - `anilist` -> native AniList screens (`AnilistMediaPage`, character, staff, profile)
/// - `kitsu` -> native Kitsu screens (`KitsuMediaPage`, profile)
/// - `simkl` -> native Simkl screens (`SimklMediaPage`, profile)
/// - `myanimelist` -> MyAnimeList screens (detail, character, person, forum topic, club,
///   news, featured, interest stack, profile)
///
/// MAL-only kinds (`forumTopic`, `club`, `news`, `featured`, `interestStack`) are guarded
/// so a foreign tracker's id is never passed to a MyAnimeList screen.
Future<void> openBookmark(BuildContext context, Bookmark bookmark) async {
  final tracker =
      AccountType.values.asNameMap()[bookmark.tracker] ?? AccountType.none;
  if (tracker == AccountType.none) {
    _cannotOpen(context);
    return;
  }
  if (bookmark.kind == BookmarkKind.user) {
    return AppRoutes.openUserProfile(context,
        tracker: tracker, username: bookmark.id);
  }
  switch (tracker) {
    case AccountType.anilist:
      return _openAnilist(context, bookmark);
    case AccountType.myanimelist:
      return _openMal(context, bookmark);
    case AccountType.none:
      _cannotOpen(context);
      return;
  }
}

Future<void> _openAnilist(BuildContext context, Bookmark bookmark) async {
  final id = int.tryParse(bookmark.id);
  if (id == null) {
    _cannotOpen(context);
    return;
  }
  switch (bookmark.kind) {
    case BookmarkKind.anime:
      return openAnilistTitle(
        context,
        category: 'anime',
        id: id,
        title: bookmark.title,
        coverUrl: bookmark.imageUrl,
      );
    case BookmarkKind.manga:
      return openAnilistTitle(
        context,
        category: 'manga',
        id: id,
        title: bookmark.title,
        coverUrl: bookmark.imageUrl,
      );
    case BookmarkKind.character:
      return openAnilistCharacter(context, id);
    case BookmarkKind.person:
      return openAnilistStaff(context, id);
    case BookmarkKind.forumTopic:
    case BookmarkKind.club:
    case BookmarkKind.news:
    case BookmarkKind.featured:
    case BookmarkKind.interestStack:
    case BookmarkKind.user:
      _cannotOpen(context);
      return;
  }
}

Future<void> _openMal(BuildContext context, Bookmark bookmark) async {
  final id = int.tryParse(bookmark.id);
  if (id == null) {
    _cannotOpen(context);
    return;
  }
  final image = bookmark.imageUrl;
  switch (bookmark.kind) {
    case BookmarkKind.anime:
      return AppRoutes.openContent(context, id: id, category: 'anime');
    case BookmarkKind.manga:
      return AppRoutes.openContent(context, id: id, category: 'manga');
    case BookmarkKind.character:
      return AppRoutes.push<void>(
          context, CharacterScreen(id: id, category: 'character'));
    case BookmarkKind.person:
      return AppRoutes.push<void>(
          context, CharacterScreen(id: id, category: 'person'));
    case BookmarkKind.forumTopic:
      _cannotOpen(context);
      return;
    case BookmarkKind.club:
      return AppRoutes.push<void>(
          context,
          ClubScreen(
              clubHtml: ClubHtml(id: id, name: bookmark.title, imgUrl: image)));
    case BookmarkKind.news:
    case BookmarkKind.featured:
      return AppRoutes.push<void>(
          context,
          FeaturedScreen(
            id: id,
            featureTitle: bookmark.title,
            imgUrl: image,
            category: bookmark.kind.name,
          ));
    case BookmarkKind.interestStack:
      return AppRoutes.push<void>(
          context,
          InterestStackDetailScreen(
            stack: InterestStack(
              url: interestStackUrl(id),
              title: bookmark.title,
              imageUrls: [if (image != null && image.isNotEmpty) image],
              username: bookmark.subtitle,
            ),
          ));
    case BookmarkKind.user:
      return;
  }
}

/// The MyAnimeList address of interest stack [id], the form its screen reads the id from.
String interestStackUrl(int id) => 'https://myanimelist.net/stacks/$id';
