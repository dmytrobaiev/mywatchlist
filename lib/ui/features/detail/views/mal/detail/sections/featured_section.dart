import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show TabType;
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_sections.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_json.dart' show jikanBestImage, jikanInt, jikanStr;
import 'package:mywatchlist/data/services/api/MAL/scrapper/anime_featured.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_response.dart';
import 'package:mywatchlist/data/services/api/mwl_api.dart';
import 'package:mywatchlist/ui/core/utils/url_formatter.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/show_featured.dart';

/// MAL featured articles about this title. A title known to have none gets
/// no section at all (no title row, no tab).
DetailSection? featuredSection(DetailData data) {
  if (!data.hasContent) return null;
  if (FeaturedArticles.isKnownEmpty(data.id, data.category)) return null;
  return DetailSection(
    TabType.Featured_Articles,
    ShowAnimeFeatured(
      animeId: data.id,
      animeName: data.title,
      category: data.category,
    ),
  );
}

/// Converts Tenrai's `/anime/{id}/articles` or `/manga/{id}/articles` response
/// into the `AnimeFeaturedResult.fromJson` payload shape.
@visibleForTesting
Map<String, dynamic> tenraiArticlesToFeaturedJson(TenraiResponse response) {
  final articles = <Map<String, dynamic>>[];
  for (final map in response.items) {
    final title = jikanStr(map['title']) ?? '';
    final url = jikanStr(map['url']) ?? '';
    if (title.isEmpty && url.isEmpty) continue;
    final tags = (map['tags'] is List)
        ? [for (final t in map['tags'] as List) if (t is String && t.isNotEmpty) t]
        : const <String>[];
    articles.add({
      'title': title,
      'text': jikanStr(map['summary'] ?? map['excerpt']) ?? '',
      'url': url,
      'imageUrl': jikanBestImage(map) ?? '',
      'author': jikanStr(map['author_username']) ?? '',
      'authorUrl': jikanStr(map['author_url']) ?? '',
      'views': jikanInt(map['views']) ?? 0,
      'tags': tags,
    });
  }
  return {'featuredArticles': articles};
}

/// The featured articles of a title: Tenrai (`/anime/{id}/articles` or
/// `/manga/{id}/articles`) first, falling back to `MwlApi` (MAL HTML). Loaded
/// once per page and shared by the detail screen and section body.
class FeaturedArticles {
  FeaturedArticles._();

  /// Longest wait for the page.
  static const Duration timeout = Duration(seconds: 20);

  /// The loader call (replaceable in tests).
  static Future<Map<String, dynamic>?> Function(int id, String category, String name)
      fetch = _fetch;

  static final Map<String, Future<AnimeFeaturedResult>> _loads = {};
  static final Set<String> _empty = {};
  static const int _maxEntries = 40;

  static String _key(int id, String category) => '$category:$id';

  static Future<Map<String, dynamic>?> _fetch(int id, String category, String name) async {
    try {
      final res = category == 'manga'
          ? await TenraiApi().getMangaArticles(id)
          : await TenraiApi().getAnimeArticles(id);
      return tenraiArticlesToFeaturedJson(res);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Tenrai articles failed for $category/$id, falling back to MwlApi: $e');
      }
      return MwlApi.i.getContentFeaturedArticles(id, category, name: name.formatForUrl());
    }
  }

  /// True once a load of this title answered with no article.
  static bool isKnownEmpty(int id, String category) => _empty.contains(_key(id, category));

  /// The articles of the title ([name] is its MAL title, used in the fallback
  /// MAL page URL). [refresh] forgets the previous answer. Throws on failure.
  static Future<AnimeFeaturedResult> load(int id, String category, String name,
      {bool refresh = false}) {
    final key = _key(id, category);
    if (refresh) _loads.remove(key);
    final known = _loads[key];
    if (known != null) return known;
    if (_loads.length >= _maxEntries) _loads.remove(_loads.keys.first);
    final future = () async {
      final response = await fetch(id, category, name).timeout(timeout);
      // A null answer is a failed page, not an empty one.
      if (response == null) throw StateError('no featured articles page');
      final result = AnimeFeaturedResult.fromJson(response);
      if (result.featuredArticles.isEmpty) {
        _empty.add(key);
      } else {
        _empty.remove(key);
      }
      return result;
    }();
    _loads[key] = future;
    future.then<void>((_) {}, onError: (Object _) {
      if (identical(_loads[key], future)) _loads.remove(key);
    });
    return future;
  }

  /// Clears cached featured article loads.
  static void clearCache() {
    _loads.clear();
    _empty.clear();
  }

  /// Forgets every answer (tests).
  @visibleForTesting
  static void reset() {
    clearCache();
    fetch = _fetch;
  }
}
