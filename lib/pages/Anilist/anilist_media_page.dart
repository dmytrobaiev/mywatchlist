import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_screen.dart';
import 'package:mywatchlist/utils/app_routes.dart';

export 'package:mywatchlist/screens/Anilist/detail/anilist_detail_screen.dart' show AnilistDetailScreen;

/// Opens the AniList title page of AniList id [id] ([AnilistDetailScreen], the MAL page's
/// layout fed by AniList); [title] and [coverUrl] show while it loads (the card that was
/// tapped).
Future<void> openAnilistMediaPage(
  BuildContext context, {
  required int id,
  String? title,
  String? coverUrl,
}) =>
    AppRoutes.push<void>(context, AnilistDetailScreen(id: id, title: title, coverUrl: coverUrl));
