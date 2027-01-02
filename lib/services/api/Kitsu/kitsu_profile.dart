import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// One day of Kitsu's activity history: what the user consumed that day.
@immutable
class KitsuActivityDay {
  final DateTime date;

  /// Episodes or chapters.
  final int units;

  /// Seconds spent.
  final int time;
  const KitsuActivityDay(this.date, {this.units = 0, this.time = 0});
}

/// What Kitsu's `stats` resource says about one kind of media.
@immutable
class KitsuMediaStats {
  /// Titles on the list, episodes or chapters consumed, and titles completed.
  final int media;
  final int units;
  final int completed;

  /// Time spent watching (anime) or reading (manga).
  final Duration time;

  /// Share of Kitsu users this one is ahead of (0-100) on time spent, `null` when Kitsu gave none.
  /// Kitsu answers a fraction (0.99): [KitsuProfiles.percentOfFraction] turns it into 99.
  final double? timePercentile;

  /// The same on titles and on episodes or chapters.
  final double? mediaPercentile;
  final double? unitsPercentile;

  /// Titles per category, most frequent first.
  final List<MapEntry<String, int>> categories;

  /// Entries per list status (from the library, not from `stats`).
  final Map<ListEntryStatus, int> statusCounts;

  /// What the user consumed day by day (`*-activity-history`), oldest first.
  final List<KitsuActivityDay> days;

  /// Titles of the list per release year (`*-favorite-year`), oldest year first.
  final List<MapEntry<int, int>> years;

  const KitsuMediaStats({
    this.media = 0,
    this.units = 0,
    this.completed = 0,
    this.time = Duration.zero,
    this.timePercentile,
    this.mediaPercentile,
    this.unitsPercentile,
    this.categories = const [],
    this.statusCounts = const {},
    this.days = const [],
    this.years = const [],
  });

  int get totalEntries => statusCounts.values.fold(0, (a, b) => a + b);

  /// Nothing to show: no title, no time, no category.
  bool get isEmpty => media == 0 && units == 0 && time == Duration.zero && categories.isEmpty;

  KitsuMediaStats withCounts(Map<ListEntryStatus, int> counts) => KitsuMediaStats(
        media: media,
        units: units,
        completed: completed,
        time: time,
        timePercentile: timePercentile,
        mediaPercentile: mediaPercentile,
        unitsPercentile: unitsPercentile,
        categories: categories,
        statusCounts: counts,
        days: days,
        years: years,
      );
}

/// What a favourite is.
enum KitsuFavouriteKind { anime, manga, character, person }

/// One favourite of a profile, in the user's order ([rank], Kitsu's `favRank`).
@immutable
class KitsuProfileFavourite {
  /// Id of the `favorites` resource (what a reorder writes to).
  final String id;
  final int rank;
  final KitsuFavouriteKind kind;
  final String itemId;
  final String? slug;
  final String name;
  final String? imageUrl;

  /// Episodes or chapters, 0 when unknown (titles only).
  final int total;

  /// Kitsu's subtype (`TV`, `movie`, `manga`…), titles only.
  final String? subtype;

  const KitsuProfileFavourite({
    required this.id,
    required this.rank,
    required this.kind,
    required this.itemId,
    required this.name,
    this.slug,
    this.imageUrl,
    this.total = 0,
    this.subtype,
  });

  bool get isTitle => kind == KitsuFavouriteKind.anime || kind == KitsuFavouriteKind.manga;

  KitsuProfileFavourite withRank(int value) => KitsuProfileFavourite(
        id: id,
        rank: value,
        kind: kind,
        itemId: itemId,
        name: name,
        slug: slug,
        imageUrl: imageUrl,
        total: total,
        subtype: subtype,
      );
}

/// A link of the user's profile (Twitter, a website…).
@immutable
class KitsuProfileLink {
  final String site;
  final String url;
  const KitsuProfileLink(this.site, this.url);
}

/// A Kitsu user as the profile screen shows it.
@immutable
class KitsuProfile {
  final String id;
  final String name;
  final String? slug;
  final String? about;
  final String? location;
  final String? gender;
  final String? birthday;
  final String? joined;
  final String? avatarUrl;
  final String? coverUrl;
  final int followers;
  final int following;
  final int ratingsCount;
  final int reviewsCount;
  final int favoritesCount;
  final int commentsCount;
  final int postsCount;
  final int reactionsCount;
  final int likesReceivedCount;
  final String? waifuName;
  final String? waifuLabel;

  /// Kitsu id, slug and picture of the waifu or husbando.
  final String? waifuId;
  final String? waifuImageUrl;

  /// The title Kitsu shows under the name (staff, moderators) and the Kitsu Pro tier (`pro`,
  /// `patron`, `ao_pro`…).
  final String? title;
  final String? proTier;
  final String? website;
  final List<String> pastNames;
  final List<KitsuProfileLink> links;

  /// Every favourite, in the user's order; [favouritesLoaded] false when the read did not
  /// include them.
  final List<KitsuProfileFavourite> favourites;
  final bool favouritesLoaded;

  /// The post the user pinned on their profile, null for none.
  final KitsuPost? pinnedPost;
  final KitsuMediaStats anime;
  final KitsuMediaStats manga;

  const KitsuProfile({
    required this.id,
    required this.name,
    this.slug,
    this.about,
    this.location,
    this.gender,
    this.birthday,
    this.joined,
    this.avatarUrl,
    this.coverUrl,
    this.followers = 0,
    this.following = 0,
    this.ratingsCount = 0,
    this.reviewsCount = 0,
    this.favoritesCount = 0,
    this.commentsCount = 0,
    this.postsCount = 0,
    this.reactionsCount = 0,
    this.likesReceivedCount = 0,
    this.waifuName,
    this.waifuLabel,
    this.waifuId,
    this.waifuImageUrl,
    this.title,
    this.proTier,
    this.website,
    this.pastNames = const [],
    this.links = const [],
    this.favourites = const [],
    this.favouritesLoaded = false,
    this.pinnedPost,
    this.anime = const KitsuMediaStats(),
    this.manga = const KitsuMediaStats(),
  });

  /// What GraphQL looks a profile up by: the slug, else the numeric id (a user may have no slug).
  String get handle => slug ?? id;

  String get webUrl => 'https://kitsu.app/users/${slug ?? id}';

  /// The husbando word when the user picked it, else waifu.
  bool get isHusbando => (waifuLabel ?? '').toLowerCase() == 'husbando';

  /// The favourites of one [kind], in the user's order.
  List<KitsuProfileFavourite> favouritesOf(KitsuFavouriteKind kind) =>
      [for (final f in favourites) if (f.kind == kind) f];

  KitsuMediaStats of(bool isAnime) => isAnime ? anime : manga;

  KitsuProfile copyWith({
    KitsuMediaStats? anime,
    KitsuMediaStats? manga,
    List<KitsuProfileFavourite>? favourites,
    int? followers,
  }) =>
      KitsuProfile(
        id: id,
        name: name,
        slug: slug,
        about: about,
        location: location,
        gender: gender,
        birthday: birthday,
        joined: joined,
        avatarUrl: avatarUrl,
        coverUrl: coverUrl,
        followers: followers ?? this.followers,
        following: following,
        ratingsCount: ratingsCount,
        reviewsCount: reviewsCount,
        favoritesCount: favoritesCount,
        commentsCount: commentsCount,
        postsCount: postsCount,
        reactionsCount: reactionsCount,
        likesReceivedCount: likesReceivedCount,
        waifuName: waifuName,
        waifuLabel: waifuLabel,
        waifuId: waifuId,
        waifuImageUrl: waifuImageUrl,
        title: title,
        proTier: proTier,
        website: website,
        pastNames: pastNames,
        links: links,
        favourites: favourites ?? this.favourites,
        favouritesLoaded: favouritesLoaded || favourites != null,
        pinnedPost: pinnedPost,
        anime: anime ?? this.anime,
        manga: manga ?? this.manga,
      );

  KitsuProfile withStats(KitsuMediaStats anime, KitsuMediaStats manga) =>
      copyWith(anime: anime, manga: manga);
}

/// Kitsu refuses more than [max] new follows in [window]: the app stops the viewer before Kitsu
/// does (and Kitsu's own refusal reads the same).
class KitsuFollowLimit {
  KitsuFollowLimit({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static KitsuFollowLimit instance = KitsuFollowLimit();

  static const int max = 50;
  static const Duration window = Duration(minutes: 5);

  final DateTime Function() _clock;
  final List<DateTime> _follows = [];

  void _prune() {
    final since = _clock().subtract(window);
    _follows.removeWhere((t) => !t.isAfter(since));
  }

  /// Whether one more follow may be sent now.
  bool get canFollow {
    _prune();
    return _follows.length < max;
  }

  /// When the next follow may be sent, null when now.
  DateTime? get nextAllowed {
    _prune();
    return _follows.length < max ? null : _follows.first.add(window);
  }

  void record() => _follows.add(_clock());
}

/// The viewer is over [KitsuFollowLimit]: nothing was sent.
class KitsuFollowLimited implements Exception {
  const KitsuFollowLimited();
}

/// Loads a Kitsu profile and everything its tabs show.
///
/// The first screen (header, Stats, Favourites, About) is ONE JSON:API request: the user with
/// its `stats` (amount consumed and percentiles, category breakdown, activity history, favourite
/// year), waifu, profile links and every favourite with its item. The tabs read their first
/// page when first shown (GraphQL `findProfileById`, one request each). Every answer is kept in
/// memory and on the device for [maxAge] through [kitsuCached]: coming back to a profile within
/// that time sends nothing; a pull to refresh reads it all again.
class KitsuProfiles {
  KitsuProfiles({
    KitsuHttp? http,
    KitsuLibrary? library,
    KitsuCatalog? catalog,
    KitsuGraphql? graphql,
    KitsuMemoryCache? cache,
    String? Function()? owner,
    KitsuFollowLimit? followLimit,
  })  : _http = http,
        _library = library,
        _catalog = catalog,
        _graphql = graphql,
        _cache = cache,
        _owner = owner,
        _followLimit = followLimit;

  static KitsuProfiles instance = KitsuProfiles();

  final KitsuHttp? _http;
  final KitsuLibrary? _library;
  final KitsuCatalog? _catalog;
  final KitsuGraphql? _graphql;
  final KitsuMemoryCache? _cache;
  final String? Function()? _owner;
  final KitsuFollowLimit? _followLimit;
  KitsuHttp get http => _http ?? KitsuHttp.instance;
  KitsuLibrary get library => _library ?? KitsuLibrary.instance;
  KitsuCatalog get catalog => _catalog ?? KitsuCatalog.instance;
  KitsuGraphql get graphql => _graphql ?? KitsuGraphql.instance;
  KitsuMemoryCache get cache => _cache ?? KitsuMemoryCache.instance;
  KitsuFollowLimit get followLimit => _followLimit ?? KitsuFollowLimit.instance;
  String get _me => (_owner ?? () => UserKitsuV2.instance.username)() ?? '';

  /// How long every profile answer is kept.
  static const Duration maxAge = Duration(minutes: 30);

  static const String _userFields =
      'name,slug,about,location,gender,birthday,createdAt,avatar,coverImage,followersCount,'
      'followingCount,ratingsCount,reviewsCount,favoritesCount,commentsCount,postsCount,'
      'mediaReactionsCount,likesReceivedCount,waifuOrHusbando,title,proTier,website,pastNames,'
      'stats,waifu,profileLinks,favorites,pinnedPost';

  static const Map<String, String> _profileQuery = {
    'include': 'stats,waifu,profileLinks.profileLinkSite,favorites.item,pinnedPost',
    'fields[posts]': 'content,contentFormatted,spoiler,nsfw,createdAt,postLikesCount,commentsCount',
    'fields[users]': _userFields,
    'fields[stats]': 'kind,statsData',
    'fields[characters]': 'canonicalName,slug,image',
    'fields[people]': 'name,image',
    'fields[favorites]': 'favRank,item',
    'fields[anime]': 'canonicalTitle,slug,posterImage,subtype,episodeCount',
    'fields[manga]': 'canonicalTitle,slug,posterImage,subtype,chapterCount',
    'fields[profileLinks]': 'url,profileLinkSite',
    'fields[profileLinkSites]': 'name',
  };

  /// Cache key of a profile: the signed-in user's is per account.
  String profileKey(String? userId) => userId == null ? 'profile:self:$_me' : 'profile:user:$userId';

  /// The profile kept from the last visit (any age), shown at once while the fresh one loads.
  KitsuProfile? kept(String? userId) => cache.peek<KitsuProfile>(profileKey(userId));

  /// The profile of Kitsu user [userId], or of the signed-in user when null, in one request (see
  /// the class). [withCounts] adds the list counts per status (five more requests per kind: the
  /// profile screen reads them from the Lists tab instead).
  Future<KitsuProfile> load({String? userId, bool withCounts = false, bool force = false}) async {
    final self = userId == null;
    var profile = await kitsuCached<KitsuProfile>(
      profileKey(userId),
      maxAge: maxAge,
      force: force,
      large: true,
      load: () => http.getJson(
        self ? '/users' : '/users/$userId',
        query: {if (self) 'filter[self]': 'true', ..._profileQuery},
        auth: self,
      ),
      keep: (json) => json is Map && KitsuDocument.from(json.cast<String, dynamic>()).data.isNotEmpty,
      parse: (json) {
        final doc = KitsuDocument.from(json is Map<String, dynamic> ? json : const {});
        if (doc.data.isEmpty) throw const KitsuHttpError(404);
        return parse(doc.data.first, doc);
      },
      cache: cache,
    );
    // The own profile opened by id (a link, a follower list) reuses this read.
    if (self) cache.put('profile:user:${profile.id}', profile, at: cache.readAt(profileKey(null)));
    if (withCounts) {
      try {
        final counts = await Future.wait([
          library.statusCounts(isAnime: true, userId: profile.id, auth: self),
          library.statusCounts(isAnime: false, userId: profile.id, auth: self),
        ]);
        profile = profile.withStats(
            profile.anime.withCounts(counts[0]), profile.manga.withCounts(counts[1]));
      } on KitsuSessionExpired {
        rethrow;
      } catch (e) {
        if (kDebugMode) debugPrint('KitsuProfiles: counts failed: $e');
      }
    }
    return profile;
  }

  /// Forgets everything kept about profile [userId] (and the own one when [self]): a pull to
  /// refresh, a reorder.
  Future<void> forget(String userId, {bool self = false}) async {
    await cache.forgetPrefix('profile:$userId:');
    await cache.forget('profile:user:$userId');
    await cache.forget('follow:$_me:$userId');
    if (self) await cache.forget(profileKey(null));
  }

  /// The favorite anime or manga of user [userId], in the user's order.
  Future<List<KitsuMedia>> favorites(String userId, {required bool isAnime}) async {
    final json = await http.getJson('/favorites', query: {
      'filter[userId]': userId,
      'filter[itemType]': isAnime ? 'Anime' : 'Manga',
      'sort': 'favRank',
      'fields[favorites]': 'favRank,item',
      'page[limit]': '${KitsuCatalog.maxPage}',
    });
    final ids = <String>[];
    for (final f in KitsuDocument.from(json).data) {
      final item = ((f['relationships'] as Map?)?['item'] as Map?)?['data'];
      if (item is Map && item['id'] != null) ids.add('${item['id']}');
    }
    return catalog.byIds(ids, isAnime: isAnime);
  }

  /// Writes a new order of the signed-in user's favourites of one kind: [ordered] is the whole
  /// kind in its new order. Only the favourites whose rank changes are sent (one PATCH each:
  /// Kitsu has no bulk write for them). Only the viewer's Save calls this.
  Future<List<KitsuProfileFavourite>> reorderFavourites(List<KitsuProfileFavourite> ordered) async {
    final ranks = [for (final f in ordered) f.rank]..sort();
    final out = <KitsuProfileFavourite>[];
    for (var i = 0; i < ordered.length; i++) {
      // The kind keeps the ranks it had; they are dealt again in the new order.
      final rank = i < ranks.length ? ranks[i] : i + 1;
      final f = ordered[i];
      if (f.rank != rank) {
        await http.patchJson('/favorites/${f.id}', {
          'data': {
            'id': f.id,
            'type': 'favorites',
            'attributes': {'favRank': rank},
          },
        });
      }
      out.add(f.withRank(rank));
    }
    return out;
  }

  /// A Kitsu percentile as a 0-100 figure. Kitsu answers a 0-1 fraction (`0.99` is 99%); a value
  /// above 1 can only already be a percentage and is kept.
  @visibleForTesting
  static double percentOfFraction(double value) => (value <= 1 ? value * 100 : value).clamp(0, 100).toDouble();

  /// The id of the follow of [userId] by the signed-in user, `null` when not following. Kept
  /// like the profile: reopening it asks nothing.
  Future<String?> followId(String userId, {bool force = false}) async {
    final me = await library.userId();
    final value = await kitsuCached<({String? id})>(
      'follow:$me:$userId',
      maxAge: maxAge,
      force: force,
      load: () => http.getJson('/follows',
          query: {
            'filter[follower]': me,
            'filter[followed]': userId,
            'fields[follows]': 'createdAt',
            'page[limit]': '1',
          },
          auth: true),
      parse: (json) {
        final data = KitsuDocument.from(json is Map<String, dynamic> ? json : const {}).data;
        return (id: data.isEmpty ? null : '${data.first['id']}');
      },
      cache: cache,
    );
    return value.id;
  }

  Future<void> _keepFollow(String me, String userId, String? followId) async {
    final key = 'follow:$me:$userId';
    await cache.forget(key);
    cache.put(key, (id: followId));
  }

  /// Follows [userId] as the signed-in user and answers the new follow's id. Only a viewer's tap
  /// calls this. Throws [KitsuFollowLimited] past [KitsuFollowLimit] (nothing is sent).
  Future<String> follow(String userId) async {
    if (!followLimit.canFollow) throw const KitsuFollowLimited();
    final me = await library.userId();
    final Map<String, dynamic> json;
    try {
      json = await http.postJson('/follows', {
        'data': {
          'type': 'follows',
          'relationships': {
            'follower': {
              'data': {'type': 'users', 'id': me}
            },
            'followed': {
              'data': {'type': 'users', 'id': userId}
            },
          },
        },
      });
    } on KitsuRateLimited {
      throw const KitsuFollowLimited();
    }
    final data = KitsuDocument.from(json).data;
    if (data.isEmpty) throw const KitsuHttpError(502);
    followLimit.record();
    final id = '${data.first['id']}';
    await _keepFollow(me, userId, id);
    return id;
  }

  /// Stops following: deletes the follow [followId] of [userId]. Only a viewer's tap calls this.
  Future<void> unfollow(String followId, {String? userId}) async {
    await http.deleteJson('/follows/$followId');
    if (userId != null) await _keepFollow(await library.userId(), userId, null);
  }

  /// The groups user [userId] belongs to, in the order Kitsu lists them.
  Future<List<KitsuGroup>> groups(String userId, {bool force = false}) => kitsuCached<List<KitsuGroup>>(
        'profile:$userId:groups',
        maxAge: maxAge,
        force: force,
        load: () => http.getJson('/group-members', query: {
          'filter[query_user]': userId,
          'include': 'group',
          'fields[groupMembers]': 'group',
          'fields[groups]': 'name,slug,membersCount,tagline,lastActivityAt,nsfw,avatar',
          'page[limit]': '20',
        }),
        parse: (json) {
          final doc = KitsuDocument.from(json is Map<String, dynamic> ? json : const {});
          final groups = <KitsuGroup>[];
          for (final member in doc.data) {
            final group = doc.related(member, 'group');
            final parsed = group == null ? null : KitsuGroup.parse(group);
            if (parsed != null) groups.add(parsed);
          }
          return groups;
        },
        cache: cache,
      );

  // -- tabs (GraphQL, by id) --------------------------------------------------

  static const String _image = 'original { url width height }';
  static const String _author = 'id name slug avatarImage { $_image }';
  static const String _mediaCard = '__typename id slug titles { canonical } posterImage { $_image }';

  static String _connection(String field, String args, String nodes) => '''
query ProfileTab(\$id: ID!, \$first: Int!, \$after: String) {
  findProfileById(id: \$id) {
    $field(first: \$first, after: \$after$args) { totalCount pageInfo { hasNextPage endCursor } nodes { $nodes } }
  }
}''';

  static const String _newest = ', sort: [{ on: CREATED_AT, direction: DESCENDING }]';

  static final Map<KitsuProfileFeed, String> _documents = {
    KitsuProfileFeed.library: _connection(
        'libraryEvents', _newest, 'id kind changedData createdAt media { $_mediaCard }'),
    KitsuProfileFeed.reactions: _connection('mediaReactions', _newest,
        'id reaction progress createdAt author { $_author } likes(first: 1) { totalCount } media { $_mediaCard }'),
    KitsuProfileFeed.posts: _connection('posts', _newest, '''
id content contentFormatted isSpoiler isNsfw createdAt
author { $_author }
media { $_mediaCard }
likes(first: 1) { totalCount }
comments(first: 1) { totalCount }'''),
    KitsuProfileFeed.followers: _connection('followers', _newest, _author),
    KitsuProfileFeed.following: _connection('following', _newest, _author),
  };

  static String _field(KitsuProfileFeed feed) => switch (feed) {
        KitsuProfileFeed.library => 'libraryEvents',
        KitsuProfileFeed.reactions => 'mediaReactions',
        KitsuProfileFeed.posts => 'posts',
        KitsuProfileFeed.followers => 'followers',
        KitsuProfileFeed.following => 'following',
      };

  @visibleForTesting
  static String documentOf(KitsuProfileFeed feed) => _documents[feed]!;

  /// One page of a tab of profile [userId]. The first page is kept ([maxAge]); the next ones
  /// are read as the list scrolls.
  Future<KitsuConnection<T>> page<T>(
    String userId,
    KitsuProfileFeed feed,
    KitsuPageArgs page,
    T? Function(Map<String, dynamic>) parseNode, {
    bool force = false,
  }) {
    Future<Object?> read() async =>
        (await graphql.execute(_documents[feed]!, variables: {'id': userId, ...page.toVariables()})).data;
    KitsuConnection<T> parse(Object? json) {
      final root = json is Map ? json['findProfileById'] : null;
      return KitsuConnection.parse(root is Map ? root[_field(feed)] : null, parseNode);
    }

    if (page.after != null) return read().then(parse);
    return kitsuCached<KitsuConnection<T>>(
      'profile:$userId:${feed.name}:${page.first}',
      maxAge: maxAge,
      force: force,
      load: read,
      parse: parse,
      cache: cache,
    );
  }

  Future<KitsuConnection<KitsuLibraryEvent>> libraryEvents(String userId, KitsuPageArgs p) =>
      page(userId, KitsuProfileFeed.library, p, KitsuLibraryEvent.parse);

  Future<KitsuConnection<KitsuReaction>> reactions(String userId, KitsuPageArgs p) =>
      page(userId, KitsuProfileFeed.reactions, p, KitsuReaction.parse);

  Future<KitsuConnection<KitsuPost>> posts(String userId, KitsuPageArgs p) =>
      page(userId, KitsuProfileFeed.posts, p, KitsuPost.parse);

  Future<KitsuConnection<KitsuAuthor>> followers(String userId, KitsuPageArgs p) =>
      page(userId, KitsuProfileFeed.followers, p, KitsuAuthor.parse);

  Future<KitsuConnection<KitsuAuthor>> followingOf(String userId, KitsuPageArgs p) =>
      page(userId, KitsuProfileFeed.following, p, KitsuAuthor.parse);

  /// A page of the user's own feed (their posts and comments, JSON:API `user_aggr`); the first
  /// page is kept ([maxAge]).
  Future<KitsuFeedPage> userFeed(String userId, {String? cursor}) {
    Future<Object?> read() => http.getJson('/feeds/user_aggr/$userId', query: {
          'include': 'subject,subject.user',
          'page[limit]': '20',
          if (cursor != null) 'page[cursor]': cursor,
        });
    KitsuFeedPage parse(Object? json) => KitsuFeedPage.parse(json is Map<String, dynamic> ? json : const {});
    if (cursor != null) return read().then(parse);
    return kitsuCached<KitsuFeedPage>('profile:$userId:feed', maxAge: maxAge, load: read, parse: parse, cache: cache);
  }

  // -- library (the Lists tab) ------------------------------------------------

  /// Library entries per request of the Lists tab (Kitsu serves up to 500).
  static const int libraryPage = 500;

  /// Title language the Lists tab writes titles in.
  String get _titleLang => catalog.account?.titleLang ?? Preferences.general.preferredTitle.name;

  static String _libraryMediaFields(bool isAnime) =>
      'canonicalTitle,titles,abbreviatedTitles,posterImage,averageRating,userCount,popularityRank,'
      'subtype,status,startDate,endDate,${isAnime ? 'episodeCount' : 'chapterCount,volumeCount'}';

  /// Every entry of [category] on the library of user [userId], with the media of each (one
  /// request per 500 entries), kept for [maxAge]. [auth] reads it as the signed-in user (their
  /// own private entries).
  Future<KitsuProfileLibrary> libraryOf(String userId, String category,
      {bool auth = false, bool force = false}) {
    final isAnime = category != 'manga';
    final lang = _titleLang;
    return kitsuCached<KitsuProfileLibrary>(
      'profile:$userId:library:$category:$lang${auth ? ':auth' : ''}',
      maxAge: maxAge,
      force: force,
      large: true,
      load: () async {
        final data = <Object?>[];
        final included = <Object?>[];
        Object? counts;
        for (var page = 0; page < 20; page++) {
          final json = await http.getJson('/library-entries',
              query: {
                'filter[userId]': userId,
                'filter[kind]': isAnime ? 'anime' : 'manga',
                'include': isAnime ? 'anime' : 'manga',
                'fields[libraryEntries]':
                    'status,progress,ratingTwenty,reconsuming,startedAt,finishedAt,progressedAt,updatedAt,${isAnime ? 'anime' : 'manga'}',
                // What a list card shows: no synopsis, no mappings (most of the weight).
                'fields[${isAnime ? 'anime' : 'manga'}]': _libraryMediaFields(isAnime),
                'sort': '-progressedAt',
                'page[limit]': '$libraryPage',
                'page[offset]': '${page * libraryPage}',
              },
              auth: auth);
          final d = json['data'];
          if (d is List) data.addAll(d);
          final inc = json['included'];
          if (inc is List) included.addAll(inc);
          counts ??= (json['meta'] as Map?)?['statusCounts'];
          if ((json['links'] as Map?)?['next'] is! String || d is! List || d.isEmpty) break;
        }
        return {
          'data': data,
          'included': included,
          'meta': {if (counts != null) 'statusCounts': counts},
        };
      },
      parse: (json) => KitsuProfileLibrary.parse(
          json is Map<String, dynamic> ? json : const {}, isAnime: isAnime, titleLang: lang),
      cache: cache,
    );
  }

  @visibleForTesting
  static KitsuProfile parse(Map<String, dynamic> user, KitsuDocument doc) {
    final a = kitsuAttrs(user);
    String? text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    int count(String k) => (a[k] as num?)?.toInt() ?? 0;
    String? image(Object? v, List<String> keys) {
      if (v is! Map) return null;
      for (final k in keys) {
        final u = text(v[k]);
        if (u != null) return u;
      }
      return null;
    }

    double? percent(Object? p, String key) =>
        p is Map && p[key] is num ? percentOfFraction((p[key] as num).toDouble()) : null;

    KitsuMediaStats stats(String prefix) {
      var media = 0, units = 0, completed = 0;
      var time = Duration.zero;
      double? timeP, mediaP, unitsP;
      var categories = <MapEntry<String, int>>[];
      var days = <KitsuActivityDay>[];
      var years = <MapEntry<int, int>>[];
      for (final s in doc.relatedAll(user, 'stats')) {
        final sa = kitsuAttrs(s);
        final kind = sa['kind'];
        final data = sa['statsData'];
        if (data is! Map || kind is! String || !kind.startsWith(prefix)) continue;
        if (kind.endsWith('amount-consumed')) {
          media = (data['media'] as num?)?.toInt() ?? 0;
          units = (data['units'] as num?)?.toInt() ?? 0;
          completed = (data['completed'] as num?)?.toInt() ?? 0;
          time = Duration(seconds: (data['time'] as num?)?.toInt() ?? 0);
          final p = data['percentiles'];
          timeP = percent(p, 'time');
          mediaP = percent(p, 'media');
          unitsP = percent(p, 'units');
        } else if (kind.endsWith('category-breakdown')) {
          final cats = data['categories'];
          if (cats is Map) {
            categories = [
              for (final e in cats.entries)
                if (e.value is num) MapEntry('${e.key}', (e.value as num).toInt()),
            ]..sort((x, y) => y.value.compareTo(x.value));
          }
        } else if (kind.endsWith('activity-history')) {
          final raw = data['days'];
          if (raw is Map) {
            days = [
              for (final e in raw.entries)
                if (DateTime.tryParse('${e.key}') case final date?)
                  KitsuActivityDay(
                    DateTime.utc(date.year, date.month, date.day),
                    units: e.value is Map ? ((e.value as Map)['units'] as num?)?.toInt() ?? 0 : 0,
                    time: e.value is Map ? ((e.value as Map)['time'] as num?)?.toInt() ?? 0 : 0,
                  ),
            ]..sort((x, y) => x.date.compareTo(y.date));
          }
        } else if (kind.endsWith('favorite-year')) {
          final raw = data['all_years'];
          if (raw is Map) {
            years = [
              for (final e in raw.entries)
                if (int.tryParse('${e.key}') case final year? when e.value is num)
                  MapEntry(year, (e.value as num).toInt()),
            ]..sort((x, y) => x.key.compareTo(y.key));
          }
        }
      }
      return KitsuMediaStats(
        media: media,
        units: units,
        completed: completed,
        time: time,
        timePercentile: timeP,
        mediaPercentile: mediaP,
        unitsPercentile: unitsP,
        categories: categories,
        days: days,
        years: years,
      );
    }

    final favRel = (user['relationships'] as Map?)?['favorites'];
    final favourites = <KitsuProfileFavourite>[];
    for (final f in doc.relatedAll(user, 'favorites')) {
      final item = doc.related(f, 'item');
      if (item == null) continue;
      final ia = kitsuAttrs(item);
      final kind = switch (item['type']) {
        'anime' => KitsuFavouriteKind.anime,
        'manga' => KitsuFavouriteKind.manga,
        'characters' => KitsuFavouriteKind.character,
        'people' => KitsuFavouriteKind.person,
        _ => null,
      };
      if (kind == null) continue;
      final name = switch (kind) {
        KitsuFavouriteKind.anime || KitsuFavouriteKind.manga => text(ia['canonicalTitle']),
        KitsuFavouriteKind.character => text(ia['canonicalName']) ?? text(ia['name']),
        KitsuFavouriteKind.person => text(ia['name']),
      };
      if (name == null) continue;
      final pictureKey = kind == KitsuFavouriteKind.anime || kind == KitsuFavouriteKind.manga
          ? 'posterImage'
          : 'image';
      favourites.add(KitsuProfileFavourite(
        id: '${f['id']}',
        rank: (kitsuAttrs(f)['favRank'] as num?)?.toInt() ?? favourites.length + 1,
        kind: kind,
        itemId: '${item['id']}',
        slug: text(ia['slug']),
        name: name,
        imageUrl: image(ia[pictureKey], const ['large', 'medium', 'original', 'small']),
        total: ((kind == KitsuFavouriteKind.manga ? ia['chapterCount'] : ia['episodeCount']) as num?)
                ?.toInt() ??
            0,
        subtype: text(ia['subtype']),
      ));
    }
    favourites.sort((x, y) => x.rank.compareTo(y.rank));

    final links = <KitsuProfileLink>[];
    for (final l in doc.relatedAll(user, 'profileLinks')) {
      final url = text(kitsuAttrs(l)['url']);
      if (url == null) continue;
      final site = doc.related(l, 'profileLinkSite');
      links.add(KitsuProfileLink(site == null ? '' : text(kitsuAttrs(site)['name']) ?? '', url));
    }
    final website = text(a['website']);

    final pinned = doc.related(user, 'pinnedPost');
    final pinnedAttrs = pinned == null ? const <String, dynamic>{} : kitsuAttrs(pinned);
    final waifu = doc.related(user, 'waifu');
    final waifuAttrs = waifu == null ? const <String, dynamic>{} : kitsuAttrs(waifu);
    return KitsuProfile(
      id: '${user['id']}',
      name: text(a['name']) ?? '',
      slug: text(a['slug']),
      about: text(a['about']),
      location: text(a['location']),
      gender: text(a['gender']),
      birthday: text(a['birthday']),
      joined: text(a['createdAt']),
      avatarUrl: image(a['avatar'], const ['large', 'medium', 'original', 'small']),
      coverUrl: image(a['coverImage'], const ['large', 'original', 'small']),
      followers: count('followersCount'),
      following: count('followingCount'),
      ratingsCount: count('ratingsCount'),
      reviewsCount: count('reviewsCount'),
      favoritesCount: count('favoritesCount'),
      commentsCount: count('commentsCount'),
      postsCount: count('postsCount'),
      reactionsCount: count('mediaReactionsCount'),
      likesReceivedCount: count('likesReceivedCount'),
      waifuName: waifu == null ? null : text(waifuAttrs['canonicalName']),
      waifuLabel: text(a['waifuOrHusbando']),
      waifuId: waifu == null ? null : '${waifu['id']}',
      waifuImageUrl: image(waifuAttrs['image'], const ['original', 'large', 'medium', 'small']),
      title: text(a['title']),
      proTier: text(a['proTier']),
      website: website,
      pastNames: [
        if (a['pastNames'] is List)
          for (final n in a['pastNames'] as List)
            if (text(n) case final name? when name != text(a['name'])) name,
      ],
      links: [
        if (website != null && !links.any((l) => l.url == website)) KitsuProfileLink('', website),
        ...links,
      ],
      favourites: favourites,
      favouritesLoaded: favRel is Map && favRel['data'] is List,
      pinnedPost: pinned == null
          ? null
          : KitsuPost(
              id: '${pinned['id']}',
              content: text(pinnedAttrs['content']) ?? '',
              contentHtml: text(pinnedAttrs['contentFormatted']),
              isSpoiler: pinnedAttrs['spoiler'] == true,
              isNsfw: pinnedAttrs['nsfw'] == true,
              createdAt: DateTime.tryParse('${pinnedAttrs['createdAt'] ?? ''}'),
              likes: (pinnedAttrs['postLikesCount'] as num?)?.toInt() ?? 0,
              comments: (pinnedAttrs['commentsCount'] as num?)?.toInt() ?? 0,
              author: KitsuAuthor(
                id: '${user['id']}',
                name: text(a['name']) ?? '',
                slug: text(a['slug']),
                avatar: image(a['avatar'], const ['large', 'medium', 'original', 'small']) == null
                    ? null
                    : KitsuImage(image(a['avatar'], const ['large', 'medium', 'original', 'small'])!),
              ),
            ),
      anime: stats('anime'),
      manga: stats('manga'),
    );
  }
}

/// The tabs of a profile read page by page.
enum KitsuProfileFeed { library, reactions, posts, followers, following }

/// One entry of a library read by the Lists tab: its card and Kitsu's exact rating.
@immutable
class KitsuProfileLibrary {
  final List<ListEntryView> entries;

  /// `ratingTwenty` (2-20) by media id, rated entries only.
  final Map<int, int> ratings;

  /// `meta.statusCounts`, null when Kitsu left it out.
  final Map<ListEntryStatus, int>? statusCounts;

  const KitsuProfileLibrary(this.entries, this.ratings, [this.statusCounts]);

  static KitsuProfileLibrary parse(Map<String, dynamic> json,
      {required bool isAnime, required String titleLang}) {
    final doc = KitsuDocument.from(json);
    final relation = isAnime ? 'anime' : 'manga';
    final entries = <ListEntryView>[];
    final ratings = <int, int>{};
    final seen = <int>{};
    for (final r in doc.data) {
      final mediaRes = doc.related(r, relation);
      if (mediaRes == null) continue;
      final media = KitsuMedia.fromResource(mediaRes, doc, titleLang: titleLang, isAnime: isAnime);
      if (media.id == 0 || !seen.add(media.id)) continue;
      final a = kitsuAttrs(r);
      entries.add(entryOf(media, a));
      final twenty = a['ratingTwenty'];
      if (twenty is num && twenty > 0) ratings[media.id] = twenty.toInt();
    }
    final counts = (doc.meta['statusCounts'] as Map?);
    int n(String key) => (counts?[key] as num?)?.toInt() ?? 0;
    return KitsuProfileLibrary(
      List.unmodifiable(entries),
      ratings,
      counts == null
          ? null
          : {
              ListEntryStatus.current: n('current'),
              ListEntryStatus.planned: n('planned'),
              ListEntryStatus.completed: n('completed'),
              ListEntryStatus.onHold: n('onHold'),
              ListEntryStatus.dropped: n('dropped'),
            },
    );
  }

  /// The card model of [media] with the library attributes [a] of its entry.
  static ListEntryView entryOf(KitsuMedia media, Map<String, dynamic> a) {
    String? date(Object? v) => v is String && v.length >= 10 ? v.substring(0, 10) : null;
    final rating = a['ratingTwenty'];
    return ListEntryView(
      id: media.id,
      category: media.category,
      title: media.title,
      otherTitles: media.otherTitles,
      imageUrl: media.posterUrl,
      largeImageUrl: media.largePosterUrl,
      mediaType: media.malMediaType,
      releaseState: media.releaseState,
      meanScore: media.meanScore,
      members: media.userCount,
      popularity: media.popularityRank,
      total: media.total,
      totalVolumes: media.totalVolumes,
      releaseStart: media.startDate,
      releaseEnd: media.endDate,
      status: listStatusOfKitsu(a['status']),
      score: rating is num ? KitsuLibrary.scoreOfTwenty(rating.toInt()) : 0,
      progress: (a['progress'] as num?)?.toInt() ?? 0,
      repeating: a['reconsuming'] == true,
      updatedAt: DateTime.tryParse('${a['progressedAt'] ?? a['updatedAt'] ?? ''}'),
      listStartDate: date(a['startedAt']),
      listFinishDate: date(a['finishedAt']),
    );
  }
}
