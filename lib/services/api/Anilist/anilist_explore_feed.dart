import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';

/// The data strips of the AniList Explore tab (everything else on the tab is drawn from the
/// app's own tables and bundled pictures, without a request).
enum AnilistExploreStrip {
  recommendations,
  reviews,
  birthdayCharacters,
  birthdayStaff,
  topCharacters,
  topStaff;

  /// Only the reviews depend on Anime / Manga: the other strips are asked once for both.
  bool get perCategory => this == reviews;

  /// The GraphQL part of the strip: only what its cards draw.
  String part(String category) => switch (this) {
        recommendations => AnilistExploreParts.recommendations,
        reviews => AnilistFeedsService.reviewsPart(category == 'manga' ? 'MANGA' : 'ANIME', perPage: 10),
        birthdayCharacters => AnilistFeedsService.peoplePart(staff: false, birthday: true),
        birthdayStaff => AnilistFeedsService.peoplePart(staff: true, birthday: true),
        topCharacters => AnilistFeedsService.peoplePart(staff: false),
        topStaff => AnilistFeedsService.peoplePart(staff: true),
      };

  /// The strip's rows of [feed] (alias [AnilistHomeParts.one]); null when the part failed.
  List<Object>? read(AnilistFeed feed) {
    const a = AnilistHomeParts.one;
    return switch (this) {
      recommendations => feed.recommendations(a),
      reviews => feed.reviews(a),
      birthdayCharacters || topCharacters => feed.people(a, isStaff: false),
      birthdayStaff || topStaff => feed.people(a, isStaff: true),
    };
  }
}

/// Lean parts of the Explore strips.
abstract final class AnilistExploreParts {
  /// The latest recommendations: the two covers and titles the card draws, nothing more.
  static const String recommendations = 'Page(perPage: 15) { recommendations(sort: [ID_DESC]) { id rating '
      'media { id type title { userPreferred } coverImage { medium large } } '
      'mediaRecommendation { id type format isAdult title { romaji english native } coverImage { large } } } }';
}

String _titleLang() {
  try {
    return Preferences.general.preferredTitle.name;
  } catch (_) {
    return 'ro';
  }
}

/// How long a strip is kept before it is asked again (pull to refresh asks at once).
const Duration kAnilistExploreMaxAge = Duration(minutes: 30);

/// The key [strip] of [category] is kept under in the app's shared cache ([QueryCache], the
/// home sections' scope, so a home refresh clears it too).
@visibleForTesting
String anilistExploreCacheKey(AnilistExploreStrip strip, String category, String titleLang) =>
    'home:anilist-explore|${strip.name}|${strip.perCategory ? category : 'all'}|$titleLang';

/// The rows of [strip] on the Explore tab of [category].
///
/// Whichever strip is asked first, every strip of the category that is not kept yet is asked
/// in the same tick: [AnilistFeedsService.homePart] sends them in ONE request (aliases of one
/// batch), and each answer is kept [kAnilistExploreMaxAge] in [QueryCache], shared by both
/// categories when the strip does not depend on it. Concurrent asks of a strip share one
/// request. [force] asks every strip again (pull to refresh). Throws when the strip failed.
Future<List<Object>> loadAnilistExploreStrip(
  AnilistFeedsService service,
  String category,
  AnilistExploreStrip strip, {
  bool force = false,
  String? titleLang,
  QueryCache? cache,
}) {
  final store = cache ?? QueryCache.instance;
  final lang = titleLang ?? _titleLang();
  late Future<List<Object>> mine;
  for (final s in AnilistExploreStrip.values) {
    final key = anilistExploreCacheKey(s, category, lang);
    final future = store.fetch<List<Object>>(
      key: key,
      fetcher: () async {
        // Not kept in memory: the service's copy on the device (AniList's raw answer, the
        // same max age) answers a restart without a request; a pull to refresh skips it.
        final feed = await service.homePart(key, (_) => s.part(category), force: force, maxAge: kAnilistExploreMaxAge);
        final rows = s.read(feed);
        if (rows == null) throw StateError('AniList did not answer ${s.name}');
        return rows;
      },
      staleAfter: kAnilistExploreMaxAge,
      expireAfter: kAnilistExploreMaxAge,
      tags: const {'home'},
      tracker: AccountType.anilist,
      forceRefresh: force,
      staleWhileRevalidate: false,
      fallbackToStaleOnError: false,
    );
    if (s == strip) {
      mine = future;
    } else {
      // Another strip's answer: its own widget reads it from the cache; a failure there is
      // shown by that widget.
      future.ignore();
    }
  }
  return mine;
}

/// A random AniList title of [category]: one page of 50 among the 2 000 most popular, one
/// title of it. One request.
Future<AnilistMedia?> anilistRandomTitle(AnilistDiscoverService service, String category, {math.Random? random}) async {
  final r = random ?? math.Random();
  final page = await service.media(
    AnilistMediaQuery(category: category, sort: 'POPULARITY_DESC'),
    page: 1 + r.nextInt(40),
    perPage: 50,
  );
  if (page.items.isEmpty) return null;
  return page.items[r.nextInt(page.items.length)];
}
