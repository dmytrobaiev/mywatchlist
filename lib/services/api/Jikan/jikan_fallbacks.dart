import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:mwl_commons/mwl_commons.dart'
    show
        ContentCharactersHtml,
        ContentCharacterHtml,
        ContentUpdateHtml,
        ContentUpdatesHtml,
        ReviewHtml,
        StaffMemberHtml;
import 'package:mywatchlist/services/api/Jikan/jikan_anime_character.dart' show AnimeCharacter;
import 'package:mywatchlist/services/api/Jikan/jikan_anime_forum.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_staff.dart' as staff;
import 'package:mywatchlist/services/api/Jikan/jikan_animeuserupdate.dart' as updates;
import 'package:mywatchlist/services/api/Jikan/jikan_anime_news.dart' show AnimeNews;
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/mal_news_page.dart';
import 'package:mywatchlist/services/api/MAL/mal_forum_api.dart';
import 'package:mywatchlist/services/api/MAL/web/friends_updates_api.dart';
import 'package:mywatchlist/services/api/MAL/models/forum/forum_models.dart' show ForumTopicsData;
import 'package:mywatchlist/services/api/jikan_source.dart' show DebugApiOverride, JikanSource;
import 'package:mywatchlist/services/api/mwl_api.dart';

/// Which source answered a [JikanFallbacks.race].
enum RaceWinner { jikan, fallback }

/// Answer of a [JikanFallbacks.race] and the source that gave it.
class RaceResult<T> {
  final T value;
  final RaceWinner winner;

  const RaceResult(this.value, this.winner);

  bool get fromJikan => winner == RaceWinner.jikan;
}

/// Both sources of a [JikanFallbacks.race] failed, or none answered within
/// the budget.
class NoSourceAnswered implements Exception {
  final Object? jikanError;
  final Object? fallbackError;
  final bool timedOut;

  const NoSourceAnswered({this.jikanError, this.fallbackError, this.timedOut = false});

  @override
  String toString() => timedOut
      ? 'NoSourceAnswered: no answer within the budget'
      : 'NoSourceAnswered: jikan=$jikanError, fallback=$fallbackError';
}

/// Sources used by the detail sections when Jikan does not answer.
///
/// Each loader returns data already converted to the Jikan models the widgets
/// display, so a section shows the same cards whatever the source. The
/// loaders are fields so tests can replace them with fakes.
class JikanFallbacks {
  JikanFallbacks._();

  /// Longest wait for a fallback source (the backend retries on its own).
  static const Duration timeout = Duration(seconds: 12);

  /// Jikan's head start in a [race]: the fallback starts when Jikan has not
  /// answered by then (at once when Jikan failed or is known to be down).
  static Duration headStart = const Duration(seconds: 3);

  /// Longest wait of a whole [race] (owner's target: about 12 s).
  static Duration budget = const Duration(seconds: 12);

  /// Jikan against a fallback source. The [jikan] leg goes through
  /// [JikanClient], which sends it to the one active data source (Jikan or
  /// Tenrai, see [JikanSource]); the fallback is usually a MyAnimeList page.
  /// The fallback starts after [headStart], or at once when the Jikan leg
  /// fails (an endpoint Tenrai lacks fails at once while Jikan is muted) or
  /// while the client skips requests ([JikanClient.isUnreachable], then the
  /// Jikan leg is not asked at all). The first answer wins, except that an
  /// EMPTY fallback answer ([isEmpty]; by default null, an empty list or map)
  /// is held while the Jikan leg is still running: it is returned only when
  /// that leg fails or the [budget] ends, so a fallback with nothing to say
  /// never hides Jikan's data (#361). The other way round too: an empty
  /// Jikan-leg answer starts the fallback at once and is returned only when
  /// the fallback fails or is empty too (Tenrai answers an empty review list
  /// for every title). When both fail, or nothing answered
  /// within [budget], it throws [NoSourceAnswered].
  static Future<RaceResult<T>> race<T>({
    required Future<T> Function() jikan,
    required Future<T> Function() fallback,
    bool Function(T value)? isEmpty,
  }) {
    final completer = Completer<RaceResult<T>>();
    final empty = isEmpty ?? _looksEmpty;
    Object? jikanError;
    Object? fallbackError;
    var jikanDone = false;
    var fallbackStarted = false;
    var fallbackDone = false;
    RaceResult<T>? heldEmpty;
    Timer? headTimer;
    Timer? budgetTimer;

    void finish(RaceResult<T>? result, [Object? error]) {
      if (completer.isCompleted) return;
      headTimer?.cancel();
      budgetTimer?.cancel();
      if (result != null) {
        completer.complete(result);
      } else {
        completer.completeError(error!);
      }
    }

    void failIfBothDone() {
      if (!jikanDone || !fallbackDone) return;
      final held = heldEmpty;
      if (held != null) {
        finish(held);
      } else {
        finish(null, NoSourceAnswered(jikanError: jikanError, fallbackError: fallbackError));
      }
    }

    void startFallback() {
      if (fallbackStarted || completer.isCompleted) return;
      fallbackStarted = true;
      headTimer?.cancel();
      Future<T>.sync(fallback).then(
        (value) {
          final result = RaceResult(value, RaceWinner.fallback);
          if (!empty(value)) {
            finish(result);
            return;
          }
          if (jikanDone) {
            // Both legs done: an empty Jikan answer held beats the failure
            // of nothing, otherwise this empty fallback answer is the result.
            finish(heldEmpty ?? result);
            return;
          }
          heldEmpty = result;
          fallbackDone = true;
        },
        onError: (Object e) {
          fallbackDone = true;
          fallbackError = e;
          failIfBothDone();
        },
      );
    }

    budgetTimer = Timer(budget, () {
      final held = heldEmpty;
      finish(held, held == null ? const NoSourceAnswered(timedOut: true) : null);
    });
    final debugOverride =
        JikanClient.instance.source?.debugOverride ?? DebugApiOverride.auto;
    if (debugOverride == DebugApiOverride.malHtml) {
      jikanDone = true;
      jikanError = 'Debug override: MAL HTML';
      startFallback();
    } else if (debugOverride == DebugApiOverride.jikanEdge ||
        debugOverride == DebugApiOverride.tenrai) {
      fallbackDone = true;
      fallbackError = 'Debug override: ${debugOverride.label}';
      Future<T>.sync(jikan).then(
        (value) => finish(RaceResult(value, RaceWinner.jikan)),
        onError: (Object e) {
          jikanDone = true;
          jikanError = e;
          failIfBothDone();
        },
      );
    } else if (JikanClient.instance.isUnreachable) {
      jikanDone = true;
      jikanError = 'Jikan skipped (unreachable)';
      startFallback();
    } else {
      headTimer = Timer(headStart, startFallback);
      Future<T>.sync(jikan).then(
        (value) {
          final result = RaceResult(value, RaceWinner.jikan);
          if (!empty(value) || fallbackDone) {
            // An empty fallback already held loses to any Jikan answer.
            finish(result);
            return;
          }
          // An EMPTY Jikan-leg answer (Tenrai has no reviews, for one) is
          // held while the fallback runs, so it never hides MAL's data.
          jikanDone = true;
          heldEmpty = result;
          startFallback();
        },
        onError: (Object e) {
          jikanDone = true;
          jikanError = e;
          if (fallbackDone) {
            failIfBothDone();
          } else {
            startFallback();
          }
        },
      );
    }
    return completer.future;
  }

  static bool _looksEmpty(Object? value) =>
      value == null ||
      (value is Iterable && value.isEmpty) ||
      (value is Map && value.isEmpty);

  /// Reviews of one title from the mwl-api `reviews` route (MAL review
  /// pages parsed by the backend), most voted first.
  static Future<List<AnimeReview>> Function(int id, String category, int page)
      reviews = _mwlReviews;

  /// Server-side sorted/filtered reviews of one title. Delegates to [reviews]
  /// for the default unfiltered `mostvoted` query so existing test stubs on
  /// [reviews] continue working transparently.
  static Future<List<AnimeReview>> Function(
    int id,
    String category,
    int page, {
    String? sort,
    String? filterCheck,
    String? preliminary,
    String? spoiler,
  }) reviewsQuery = _mwlReviewsQuery;

  /// Forum topics of one title from MyAnimeList's forum page
  /// (`forum/?animeid=` / `mangaid=`).
  static Future<List<AnimeForum>> Function(int id, String category) forum =
      _malForum;

  /// Characters, voice actors and staff from the mwl-api `content/characters`
  /// route (MAL characters page parsed by the backend).
  static Future<ContentCharactersHtml?> Function(int id, String category)
      characters = _mwlCharacters;

  /// News of one title from MyAnimeList's own page (`<category>/<id>/_/news`,
  /// parsed on the device off the UI isolate); the page has no next pages.
  static Future<List<AnimeNews>> Function(int id, String category) news =
      MalNewsPage.fetch;

  /// Members' latest list updates of one title from the "Recently Updated
  /// By" table of MAL's stats page (`?m=all`), read and parsed on the phone
  /// (off the UI isolate). Tenrai has no `userupdates`, so this is the only
  /// source while Jikan is muted.
  static Future<updates.AnimeUserUpdatesResponse> Function(
      int id, String category, int page) userUpdates = _malUserUpdates;

  /// Members' latest list updates via the backend `content/updates` route
  /// (third source in the user-updates race to bypass per-device MAL rate limits).
  static Future<updates.AnimeUserUpdatesResponse> Function(
      int id, String category, int page) mwlUserUpdates = _mwlUserUpdates;

  /// Lifetime of in-memory cached user-updates responses per title.
  static const Duration userUpdatesCacheTtl = Duration(seconds: 60);
  static final Map<String, _TimedValue<updates.AnimeUserUpdatesResponse>>
      _userUpdatesCache = {};

  /// Returns a fresh cached user-updates response for [id]/[category]/[page], or null.
  static updates.AnimeUserUpdatesResponse? cachedUserUpdates(
      int id, String category, int page) {
    final key = '$category:$id:$page';
    final entry = _userUpdatesCache[key];
    if (entry == null) return null;
    if (DateTime.now().isAfter(entry.expires)) {
      _userUpdatesCache.remove(key);
      return null;
    }
    return entry.value;
  }

  /// Stores a non-empty user-updates response in memory for [userUpdatesCacheTtl].
  static void cacheUserUpdates(
    int id,
    String category,
    int page,
    updates.AnimeUserUpdatesResponse response,
  ) {
    if (response.data.isEmpty) return;
    if (_userUpdatesCache.length >= 24) {
      _userUpdatesCache.remove(_userUpdatesCache.keys.first);
    }
    _userUpdatesCache['$category:$id:$page'] = _TimedValue(
      response,
      DateTime.now().add(userUpdatesCacheTtl),
    );
  }

  /// Clears cached fallback responses (e.g. when switching debug API source).
  static void clearCache() {
    _forumMemo.clear();
    _userUpdatesCache.clear();
  }

  /// Restores the real sources and timings (tests).
  @visibleForTesting
  static void reset() {
    news = MalNewsPage.fetch;
    userUpdates = _malUserUpdates;
    mwlUserUpdates = _mwlUserUpdates;
    reviews = _mwlReviews;
    reviewsQuery = _mwlReviewsQuery;
    forum = _malForum;
    characters = _mwlCharacters;
    headStart = const Duration(seconds: 3);
    budget = const Duration(seconds: 12);
    _forumMemo.clear();
    _userUpdatesCache.clear();
  }

  /// Recent forum loads, so the forum section asking again right after a
  /// failed race shares that answer instead of waiting a second time.
  static final Map<String, _Memo<List<AnimeForum>>> _forumMemo = {};
  static const Duration _memoTtl = Duration(seconds: 20);

  static Future<List<AnimeReview>> _mwlReviews(
      int id, String category, int page) async {
    // No answer from the backend fails (#361): an empty list would win the race.
    final list = await MwlApi.i
        .requireReviewList(id: id, category: category, page: page)
        .timeout(timeout);
    return list.map(reviewFromHtml).toList();
  }

  static Future<List<AnimeReview>> _mwlReviewsQuery(
    int id,
    String category,
    int page, {
    String? sort,
    String? filterCheck,
    String? preliminary,
    String? spoiler,
  }) async {
    final isDefault = (sort == null || sort == 'mostvoted') &&
        (filterCheck == null || filterCheck.isEmpty) &&
        (preliminary == null || preliminary.isEmpty) &&
        (spoiler == null || spoiler.isEmpty);
    if (isDefault) return reviews(id, category, page);
    final list = await MwlApi.i
        .requireReviewList(
          id: id,
          category: category,
          page: page,
          sort: sort,
          filterCheck: filterCheck,
          preliminary: preliminary,
          spoiler: spoiler,
        )
        .timeout(timeout);
    return list.map(reviewFromHtml).toList();
  }

  /// Page [page] of MAL's "Recently Updated By" table (all members), read on
  /// the phone (`?m=all`, no session needed).
  static Future<updates.AnimeUserUpdatesResponse> _malUserUpdates(
      int id, String category, int page) async {
    final html = await FriendsUpdatesApi()
        .fetchAll(category, id, page: page)
        .timeout(timeout);
    return userUpdatesFromHtml(html);
  }

  /// Page [page] of MAL's "Recently Updated By" table via the backend `content/updates` route.
  static Future<updates.AnimeUserUpdatesResponse> _mwlUserUpdates(
      int id, String category, int page) async {
    final html = await MwlApi.i
        .getContentUpdates(id, category, page: page)
        .timeout(timeout);
    return userUpdatesFromHtml(html);
  }

  static Future<List<AnimeForum>> _malForum(int id, String category) {
    final key = '$category:$id';
    final generation = JikanClient.instance.retryGeneration;
    final memo = _forumMemo[key];
    if (memo != null && memo.isFresh(generation)) return memo.future;
    _forumMemo.removeWhere((_, m) => !m.isFresh(generation));
    final future = _loadMalForum(id, category);
    _forumMemo[key] = _Memo(future, DateTime.now().add(_memoTtl), generation);
    future.then<void>((_) {}, onError: (_) {});
    return future;
  }

  static Future<List<AnimeForum>> _loadMalForum(int id, String category) async {
    final isManga = category == 'manga';
    final topics = await MalForumApi()
        .getForumTopics(
          animeId: isManga ? null : id,
          mangaId: isManga ? id : null,
          fromHtml: true,
        )
        .timeout(timeout);
    if (topics == null) throw StateError('MAL forum page unavailable');
    return (topics.data ?? const <ForumTopicsData>[])
        .map(forumFromMal)
        .toList();
  }

  static Future<ContentCharactersHtml?> _mwlCharacters(
      int id, String category) async {
    final page =
        await MwlApi.i.getContentCharacters(id, category: category).timeout(timeout);
    // No answer from the backend fails (#361) instead of answering "nothing".
    if (page == null) throw StateError('mwl-api characters page unavailable');
    return page;
  }
}

class _Memo<T> {
  final Future<T> future;
  final DateTime expires;
  final int generation;

  _Memo(this.future, this.expires, this.generation);

  bool isFresh(int currentGeneration) =>
      generation == currentGeneration && DateTime.now().isBefore(expires);
}

class _TimedValue<T> {
  final T value;
  final DateTime expires;

  const _TimedValue(this.value, this.expires);
}

final DateFormat _malReviewDate = DateFormat('MMM d, yyyy', 'en_US');

/// A review parsed from MAL's page, in the Jikan shape. The page shows the
/// date as `Oct 27, 2026`; it becomes an ISO date (null when unreadable).
AnimeReview reviewFromHtml(ReviewHtml html) {
  String? date;
  final raw = html.timeAdded?.trim();
  if (raw != null && raw.isNotEmpty) {
    try {
      date = _malReviewDate.parseLoose(raw).toIso8601String();
    } catch (_) {
      date = null;
    }
  }
  final r = html.reactions;
  int? count(String name) => r[name];
  final overall = r.values.fold<int>(0, (a, b) => a + b);
  final tags = html.tags;
  final id = html.id;
  return AnimeReview(
    malId: id,
    url: id == null ? null : 'https://myanimelist.net/reviews.php?id=$id',
    user: User(
      username: html.username,
      url: html.username == null
          ? null
          : 'https://myanimelist.net/profile/${html.username}',
      images: html.userPicture?.best == null
          ? null
          : Images(jpg: ImageFormat(imageUrl: html.userPicture!.best)),
    ),
    date: date,
    review: html.reviewText,
    score: int.tryParse(html.overallRating?.trim() ?? ''),
    tags: tags,
    isPreliminary: tags.any((t) => t.toLowerCase() == 'preliminary'),
    isSpoiler: false,
    reactions: Reactions(
      overall: overall,
      nice: count('Nice'),
      loveIt: count('Love it'),
      funny: count('Funny'),
      confusing: count('Confusing'),
      informative: count('Informative'),
      wellWritten: count('Well-written'),
      creative: count('Creative'),
    ),
  );
}

/// A topic of MAL's forum (API or page) in the Jikan shape.
AnimeForum forumFromMal(ForumTopicsData topic) {
  final last = topic.lastPostCreatedBy?.name;
  final lastDate =
      topic.lastPostCreatedAt?.toIso8601String() ?? topic.lastPostTimeText;
  return AnimeForum(
    malId: topic.id,
    url: topic.id == null
        ? null
        : 'https://myanimelist.net/forum/?topicid=${topic.id}',
    title: topic.title,
    date: topic.createdAt?.toIso8601String(),
    authorUsername: topic.createdBy?.name,
    // MAL counts the first post; Jikan counts the replies.
    comments: topic.numberOfPosts,
    lastComment: last == null && lastDate == null
        ? null
        : LastComment(authorUsername: last, date: lastDate),
  );
}

Map<String, dynamic> _images(String? url) => {
      'jpg': {'image_url': url},
    };

/// A character of MAL's characters page in the Jikan shape.
AnimeCharacter characterFromHtml(ContentCharacterHtml html) {
  return AnimeCharacter.fromJson({
    'character': {
      'mal_id': html.id,
      'url': 'https://myanimelist.net/character/${html.id}',
      'images': _images(html.image?.best),
      'name': html.name,
    },
    'role': html.role,
    'favorites': html.favorites,
    'voice_actors': [
      for (final va in html.voiceActors)
        {
          'person': {
            'mal_id': va.id,
            'url': 'https://myanimelist.net/people/${va.id}',
            'images': _images(va.image?.best),
            'name': va.name,
          },
          'language': va.language,
        },
    ],
  });
}

/// A staff member of MAL's characters page in the Jikan shape (the page
/// gives the positions as one comma-separated text).
staff.AnimeStaff staffFromHtml(StaffMemberHtml html) {
  final positions = (html.role ?? '')
      .split(',')
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  return staff.AnimeStaff.fromJson({
    'person': {
      'mal_id': html.id,
      'url': 'https://myanimelist.net/people/${html.id}',
      'images': _images(html.image?.best),
      'name': html.name,
    },
    'positions': positions,
  });
}

/// A page of MAL's "Recently Updated By" table in the Jikan `userupdates`
/// shape.
updates.AnimeUserUpdatesResponse userUpdatesFromHtml(ContentUpdatesHtml html) {
  return updates.AnimeUserUpdatesResponse(
    data: html.updates.map(userUpdateFromHtml).toList(),
    pagination: updates.Pagination(hasNextPage: html.hasNextPage),
  );
}

/// One row of MAL's "Recently Updated By" table in the Jikan shape.
updates.AnimeUserUpdate userUpdateFromHtml(ContentUpdateHtml html) {
  final image = html.imageUrl;
  return updates.AnimeUserUpdate(
    user: updates.User(
      username: html.username,
      url: 'https://myanimelist.net/profile/${Uri.encodeComponent(html.username)}',
      images: image == null
          ? null
          : updates.Images(jpg: updates.ImageFormat(imageUrl: image)),
    ),
    score: html.score,
    status: html.status,
    episodesSeen: html.episodesSeen,
    episodesTotal: html.episodesTotal,
    volumesRead: html.volumesRead,
    volumesTotal: html.volumesTotal,
    chaptersRead: html.chaptersRead,
    chaptersTotal: html.chaptersTotal,
    date: html.date,
  );
}
