import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/person/simkl_full_cast_screen.dart';
import 'package:mywatchlist/screens/Simkl/person/simkl_person_screen.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_lookup.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart' show openSimklMedia;

/// Opens the Simkl person page of the TMDB person [tmdbPersonId]; [name] is the page's title
/// until the person is loaded.
Future<void> openSimklPerson(
  BuildContext context,
  int tmdbPersonId, {
  String? name,
  SimklTmdbClient? client,
  SimklTmdbLookup? lookup,
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SimklPersonScreen(
        tmdbPersonId: tmdbPersonId,
        name: name,
        client: client,
        lookup: lookup,
      ),
    ));

/// Opens the full cast and crew of the TMDB movie (or show, [isTv]) [tmdbId].
Future<void> openSimklFullCast(
  BuildContext context,
  int tmdbId, {
  required bool isTv,
  String? title,
  SimklTmdbClient? client,
  SimklTmdbLookup? lookup,
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SimklFullCastScreen(tmdbId: tmdbId, isTv: isTv, title: title, client: client, lookup: lookup),
    ));

/// Opens the Simkl page of a TMDB title: finds its Simkl id ([SimklTmdbLookup], a dialog with a
/// spinner meanwhile), then opens it with `openSimklMedia`. A snackbar says so when Simkl does
/// not list the title or cannot be reached.
Future<void> openSimklTmdbTitle(
  BuildContext context, {
  required int tmdbId,
  required bool isTv,
  SimklTmdbLookup? lookup,
}) async {
  final finder = lookup ?? SimklTmdbLookup.instance;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  var open = true;
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: Center(
        child: Semantics(
          label: S.current.Skpe_Opening,
          child: const CircularProgressIndicator(),
        ),
      ),
    ),
  ).whenComplete(() => open = false));

  SimklMedia? media;
  String? problem;
  try {
    media = await finder.find(tmdbId, isTv: isTv);
    if (media == null) problem = S.current.Skpe_Not_On_Simkl;
  } catch (e) {
    if (kDebugMode) debugPrint('Simkl lookup of TMDB ${isTv ? 'tv' : 'movie'} $tmdbId failed: $e');
    problem = S.current.Skpe_Simkl_Unreachable;
  }
  if (open && navigator.mounted) navigator.pop();
  if (problem != null) {
    messenger?.showSnackBar(SnackBar(content: Text(problem)));
    return;
  }
  if (context.mounted && media != null) await openSimklMedia(context, media);
}
