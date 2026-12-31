import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;

/// One media-category statistics card inside [UnifiedProfileScreen]
/// (Anime, Manga, or Simkl TV Shows / Movies).
@immutable
class UnifiedMediaStatBucket {
  const UnifiedMediaStatBucket({
    required this.key,
    required this.label,
    required this.totalEntries,
    required this.current,
    required this.completed,
    required this.onHold,
    required this.dropped,
    required this.planned,
    this.unitsConsumed = 0,
    this.unitsLabel = 'Episodes',
    this.days = 0,
    this.meanScore = 0,
  });

  final String key;
  final String label;
  final int totalEntries;
  final int current;
  final int completed;
  final int onHold;
  final int dropped;
  final int planned;
  final int unitsConsumed;
  final String unitsLabel;
  final double days;
  final double meanScore;
}

/// One favorite item shown in [UnifiedProfileScreen]'s Favorites tab.
@immutable
class UnifiedProfileFavorite {
  const UnifiedProfileFavorite({
    required this.id,
    this.malId,
    required this.title,
    this.imageUrl,
    required this.category,
  });

  final int id;
  final int? malId;
  final String title;
  final String? imageUrl;
  final String category;
}

/// Canonical, tracker-agnostic Profile model rendered by [UnifiedProfileScreen]
/// regardless of whether Main List is MAL, AniList, Kitsu, or Simkl.
@immutable
class UnifiedProfileSnapshot {
  const UnifiedProfileSnapshot({
    required this.source,
    required this.username,
    this.avatarUrl,
    this.bannerUrl,
    this.joined,
    this.location,
    this.bio,
    this.externalUrl,
    this.statBuckets = const <UnifiedMediaStatBucket>[],
    this.favoriteAnime = const <UnifiedProfileFavorite>[],
    this.favoriteManga = const <UnifiedProfileFavorite>[],
    this.favoriteCharacters = const <UnifiedProfileFavorite>[],
    this.favoritePeople = const <UnifiedProfileFavorite>[],
  });

  final AccountType source;
  final String username;
  final String? avatarUrl;
  final String? bannerUrl;
  final String? joined;
  final String? location;
  final String? bio;
  final String? externalUrl;
  final List<UnifiedMediaStatBucket> statBuckets;
  final List<UnifiedProfileFavorite> favoriteAnime;
  final List<UnifiedProfileFavorite> favoriteManga;
  final List<UnifiedProfileFavorite> favoriteCharacters;
  final List<UnifiedProfileFavorite> favoritePeople;

  bool get hasFavorites =>
      favoriteAnime.isNotEmpty ||
      favoriteManga.isNotEmpty ||
      favoriteCharacters.isNotEmpty ||
      favoritePeople.isNotEmpty;
}
