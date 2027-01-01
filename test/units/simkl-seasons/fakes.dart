import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Fixtures saved from the live metadata API (`/tmdb/tv/{id}` and `/tmdb/tv/{id}/season/1`,
/// trimmed): 1399 = Game of Thrones, 46004 = Date A Live.
Object? fixtureJson(String name) =>
    jsonDecode(File('test/units/simkl-seasons/fixtures/$name').readAsStringSync());

/// Drops every picture path so a widget test never asks the network for one.
Object? withoutPictures(Object? json) {
  if (json is Map) {
    return {
      for (final e in json.entries)
        if (!const {'poster_path', 'profile_path', 'still_path', 'images'}.contains(e.key))
          e.key: withoutPictures(e.value),
    };
  }
  if (json is List) return [for (final e in json) withoutPictures(e)];
  return json;
}

/// A TMDB client answering from the fixtures, recording the paths asked.
SimklTmdbClient fakeTmdb({List<String>? calls}) => SimklTmdbClient(
      language: () => 'en',
      parse: SimklTmdbClient.inline,
      fetch: (uri) async {
        calls?.add(uri.path);
        final file = switch (uri.path) {
          '/tmdb/tv/1399' => 'tmdb_tv_1399.json',
          '/tmdb/tv/1399/season/1' => 'tmdb_tv_1399_season_1.json',
          '/tmdb/tv/46004' => 'tmdb_tv_46004.json',
          '/tmdb/tv/46004/season/1' => 'tmdb_tv_46004_season_1.json',
          _ => null,
        };
        if (file == null) return http.Response('{}', 404);
        return http.Response.bytes(utf8.encode(jsonEncode(withoutPictures(fixtureJson(file)))), 200);
      },
    );

/// Simkl's `/tv/episodes/{id}` of a show with [seasons] regular seasons of [perSeason]
/// episodes, plus one special.
List<SimklEpisode> showEpisodes({int seasons = 2, int perSeason = 10}) => [
      const SimklEpisode(title: 'Special', season: 0, number: 1, isSpecial: true),
      for (var s = 1; s <= seasons; s++)
        for (var n = 1; n <= perSeason; n++) SimklEpisode(title: 'S${s}E$n', season: s, number: n),
    ];

ListEntryView entry(int id, {required SimklKind kind, int progress = 0, int total = 20}) => ListEntryView(
      id: id,
      category: kind.category,
      title: 'Title',
      status: ListEntryStatus.current,
      progress: progress,
      total: total,
    );

/// Records [setProgress] instead of writing to Simkl.
class FakeLists extends SimklListService {
  FakeLists(SimklKind kind) : super(kind: kind);

  final List<int> targets = [];

  @override
  Future<ListEntryView> setProgress(ListEntryView entry, int target) async {
    targets.add(target);
    return entry.copyWith(progress: target);
  }
}
