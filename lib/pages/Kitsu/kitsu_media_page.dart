import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_screen.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media_detail.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';

/// The native Kitsu title page ([KitsuDetailScreen], MAL's layout, Kitsu's data only), by
/// Kitsu id or slug. Kept as the public name every Kitsu screen opens (`openKitsuTitle`).
class KitsuMediaPage extends StatelessWidget {
  final KitsuMediaKind kind;

  /// Kitsu id or slug, at least one.
  final String? id;
  final String? slug;

  /// Shown while the record loads (the tile that was tapped).
  final String? title;
  final String? posterUrl;
  final KitsuMediaDetailService? service;

  /// The user's library and favourites; defaults to [KitsuMyLibrary.instance].
  final KitsuMyLibrary? library;

  /// Whether to read the user's side; defaults to "a Kitsu account is signed in".
  final bool? signedIn;

  /// Test seams: the signed-in username, the card statuses, the clock.
  final String? user;
  final ListStatusCache? statuses;
  final DateTime Function()? clock;

  const KitsuMediaPage({
    super.key,
    required this.kind,
    this.id,
    this.slug,
    this.title,
    this.posterUrl,
    this.service,
    this.library,
    this.signedIn,
    this.user,
    this.statuses,
    this.clock,
  }) : assert(id != null || slug != null, 'give an id or a slug');

  @override
  Widget build(BuildContext context) => KitsuDetailScreen(
        kind: kind,
        id: id,
        slug: slug,
        title: title,
        posterUrl: posterUrl,
        service: service,
        library: library,
        signedIn: signedIn,
        user: user,
        statuses: statuses,
        clock: clock,
      );
}
