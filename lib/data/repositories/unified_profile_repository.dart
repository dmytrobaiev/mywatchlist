import 'package:mywatchlist/data/services/api/Anilist/anilist_profile_service.dart';
import 'package:mywatchlist/data/services/api/Kitsu/kitsu_profile.dart';
import 'package:mywatchlist/data/services/api/MAL/user_anime_statistics.dart'
    show ListStats;
import 'package:mywatchlist/data/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/data/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/data/services/user/user_simkl_v2.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/models/unified_profile_model.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:mywatchlist/ui/features/profile/views/user_profile_data.dart';

/// Loads a canonical [UnifiedProfileSnapshot] for whichever tracker is the
/// active **Main List** (`MAL`, `AniList`, `Kitsu`, or `Simkl`), so
/// `UnifiedProfileScreen` renders one identical UI across every tracker.
class UnifiedProfileRepository {
  const UnifiedProfileRepository();

  static const UnifiedProfileRepository instance = UnifiedProfileRepository();

  Future<UnifiedProfileSnapshot> loadSelf(
    AccountType tracker, {
    bool forceRefresh = false,
  }) async {
    return switch (tracker) {
      AccountType.anilist => _loadAnilist(forceRefresh: forceRefresh),
      AccountType.kitsu => _loadKitsu(forceRefresh: forceRefresh),
      AccountType.simkl => _loadSimkl(forceRefresh: forceRefresh),
      _ => _loadMal(forceRefresh: forceRefresh),
    };
  }

  static UnifiedMediaStatBucket _bucketFromListStats({
    required String key,
    required String label,
    required String unitsLabel,
    required ListStats stats,
  }) =>
      UnifiedMediaStatBucket(
        key: key,
        label: label,
        totalEntries: stats.totalEntries,
        current: stats.current,
        completed: stats.completed,
        onHold: stats.onHold,
        dropped: stats.dropped,
        planned: stats.planned,
        unitsConsumed: stats.progress,
        unitsLabel: unitsLabel,
        days: stats.days ?? 0,
        meanScore: stats.meanScore ?? 0,
      );

  Future<UnifiedProfileSnapshot> _loadMal({bool forceRefresh = false}) async {
    final data = await UserProfileRepository.instance
        .watch(null, forceRefresh: forceRefresh)
        .first;
    final buckets = <UnifiedMediaStatBucket>[
      _bucketFromListStats(
        key: 'anime',
        label: 'Anime',
        unitsLabel: 'Episodes',
        stats: data.anime,
      ),
      if (data.manga.totalEntries > 0)
        _bucketFromListStats(
          key: 'manga',
          label: 'Manga',
          unitsLabel: 'Chapters',
          stats: data.manga,
        ),
    ];
    return UnifiedProfileSnapshot(
      source: AccountType.myanimelist,
      username: data.username,
      avatarUrl: data.pictureUrl,
      joined: data.joined,
      location: data.location,
      bio: data.about,
      externalUrl: data.profileUrl,
      statBuckets: buckets,
      favoriteAnime: [
        for (final f in data.favorites.anime)
          UnifiedProfileFavorite(
            id: f.id,
            malId: f.id,
            title: f.title,
            imageUrl: f.imageUrl,
            category: 'anime',
          ),
      ],
      favoriteManga: [
        for (final f in data.favorites.manga)
          UnifiedProfileFavorite(
            id: f.id,
            malId: f.id,
            title: f.title,
            imageUrl: f.imageUrl,
            category: 'manga',
          ),
      ],
      favoriteCharacters: [
        for (final f in data.favorites.characters)
          UnifiedProfileFavorite(
            id: f.id,
            malId: f.id,
            title: f.title,
            imageUrl: f.imageUrl,
            category: 'character',
          ),
      ],
      favoritePeople: [
        for (final f in data.favorites.people)
          UnifiedProfileFavorite(
            id: f.id,
            malId: f.id,
            title: f.title,
            imageUrl: f.imageUrl,
            category: 'person',
          ),
      ],
    );
  }

  Future<UnifiedProfileSnapshot> _loadAnilist({bool forceRefresh = false}) async {
    final profile =
        await AnilistProfileService.instance.load(force: forceRefresh);
    final data = profile.data;
    final buckets = <UnifiedMediaStatBucket>[
      _bucketFromListStats(
        key: 'anime',
        label: 'Anime',
        unitsLabel: 'Episodes',
        stats: profile.anime.list,
      ),
      if (profile.manga.list.totalEntries > 0)
        _bucketFromListStats(
          key: 'manga',
          label: 'Manga',
          unitsLabel: 'Chapters',
          stats: profile.manga.list,
        ),
    ];
    return UnifiedProfileSnapshot(
      source: AccountType.anilist,
      username: data.username,
      avatarUrl: data.pictureUrl,
      bannerUrl: profile.bannerUrl,
      joined: data.joined,
      bio: profile.about,
      externalUrl: 'https://anilist.co/user/${data.username}',
      statBuckets: buckets,
      favoriteAnime: [
        for (final f in profile.favorites.anime)
          UnifiedProfileFavorite(
            id: f.id,
            malId: f.malId,
            title: f.title,
            imageUrl: f.imageUrl,
            category: 'anime',
          ),
      ],
      favoriteManga: [
        for (final f in profile.favorites.manga)
          UnifiedProfileFavorite(
            id: f.id,
            malId: f.malId,
            title: f.title,
            imageUrl: f.imageUrl,
            category: 'manga',
          ),
      ],
      favoriteCharacters: [
        for (final f in profile.favorites.characters)
          UnifiedProfileFavorite(
            id: f.id,
            title: f.title,
            imageUrl: f.imageUrl,
            category: 'character',
          ),
      ],
      favoritePeople: [
        for (final f in profile.favorites.staff)
          UnifiedProfileFavorite(
            id: f.id,
            title: f.title,
            imageUrl: f.imageUrl,
            category: 'person',
          ),
      ],
    );
  }

  Future<UnifiedProfileSnapshot> _loadKitsu({bool forceRefresh = false}) async {
    final profile = await KitsuProfiles.instance.load();
    UnifiedMediaStatBucket mapStats(
      String key,
      String label,
      String unitsLabel,
      KitsuMediaStats s,
    ) =>
        UnifiedMediaStatBucket(
          key: key,
          label: label,
          totalEntries: s.totalEntries > 0 ? s.totalEntries : s.media,
          current: s.statusCounts[ListEntryStatus.current] ?? 0,
          completed: s.statusCounts[ListEntryStatus.completed] ?? s.completed,
          onHold: s.statusCounts[ListEntryStatus.onHold] ?? 0,
          dropped: s.statusCounts[ListEntryStatus.dropped] ?? 0,
          planned: s.statusCounts[ListEntryStatus.planned] ?? 0,
          unitsConsumed: s.units,
          unitsLabel: unitsLabel,
          days: s.time.inMinutes / 1440.0,
        );

    final buckets = <UnifiedMediaStatBucket>[
      mapStats('anime', 'Anime', 'Episodes', profile.anime),
      if (profile.manga.media > 0 || profile.manga.totalEntries > 0)
        mapStats('manga', 'Manga', 'Chapters', profile.manga),
    ];
    final slug = profile.slug ?? profile.name;
    return UnifiedProfileSnapshot(
      source: AccountType.kitsu,
      username: profile.name,
      avatarUrl: profile.avatarUrl,
      bannerUrl: profile.coverUrl,
      joined: profile.joined,
      location: profile.location,
      bio: profile.about,
      externalUrl: 'https://kitsu.app/users/$slug',
      statBuckets: buckets,
    );
  }

  Future<UnifiedProfileSnapshot> _loadSimkl({bool forceRefresh = false}) async {
    final user = UserSimklV2.instance;
    final username = user.username ?? 'Simkl';
    final buckets = <UnifiedMediaStatBucket>[];
    final favoriteAnime = <UnifiedProfileFavorite>[];

    for (final kind in SimklKind.values) {
      try {
        final service = SimklListService.of(kind);
        final entries = await service.entries(force: forceRefresh);
        if (entries.isEmpty) continue;
        final counts = <ListEntryStatus, int>{};
        var scoredCount = 0;
        var scoreSum = 0.0;
        var units = 0;
        for (final e in entries) {
          if (e.status != null) {
            counts[e.status!] = (counts[e.status!] ?? 0) + 1;
          }
          if (e.score > 0) {
            scoredCount++;
            scoreSum += e.score;
          }
          units += e.progress;
        }
        final kindLabel = switch (kind) {
          SimklKind.tv => 'TV Shows',
          SimklKind.movie => 'Movies',
          SimklKind.anime => 'Anime',
        };
        buckets.add(
          UnifiedMediaStatBucket(
            key: kind.category,
            label: kindLabel,
            totalEntries: entries.length,
            current: counts[ListEntryStatus.current] ?? 0,
            completed: counts[ListEntryStatus.completed] ?? 0,
            onHold: counts[ListEntryStatus.onHold] ?? 0,
            dropped: counts[ListEntryStatus.dropped] ?? 0,
            planned: counts[ListEntryStatus.planned] ?? 0,
            unitsConsumed: units,
            unitsLabel: kind == SimklKind.movie ? 'Movies' : 'Episodes',
            meanScore: scoredCount > 0 ? scoreSum / scoredCount : 0,
          ),
        );
        if (kind == SimklKind.anime) {
          final top = entries.where((e) => e.score >= 9).take(12);
          for (final e in top) {
            favoriteAnime.add(
              UnifiedProfileFavorite(
                id: e.id,
                malId: e.malId,
                title: e.title,
                imageUrl: e.imageUrl,
                category: 'anime',
              ),
            );
          }
        }
      } catch (_) {}
    }

    return UnifiedProfileSnapshot(
      source: AccountType.simkl,
      username: username,
      avatarUrl: UserManager.instance.getUserByTracker(AccountType.simkl)?.profileImage,
      externalUrl: 'https://simkl.com/',
      statBuckets: buckets,
      favoriteAnime: favoriteAnime,
    );
  }
}
