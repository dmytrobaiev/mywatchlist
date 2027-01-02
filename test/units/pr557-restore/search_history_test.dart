import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/screens/search/search_history.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _anime(int id, String title) => {
      'id': id,
      'title': title,
      'main_picture': {'medium': 'https://cdn.myanimelist.net/$id.jpg', 'large': 'https://cdn.myanimelist.net/$id.jpg'},
    };

void main() {
  setUp(SearchHistory.resetForTest);

  test('opening a title before the history was read keeps the saved titles', () async {
    SharedPreferences.setMockInitialValues({
      'search_recent_anime': [json.encode(_anime(21, 'One Piece'))],
      'search_query_history': ['sample_user'],
    });
    final history = SearchHistory.instance;

    await history.addRecentAnime(Anime.fromMAlJson(_anime(36028, 'Golden Kamuy')));
    await history.addQuery('frieren');

    expect(history.recentAnime.map((a) => a.title), ['Golden Kamuy', 'One Piece']);
    expect(history.queries, ['frieren', 'sample_user']);
    final saved = (await SharedPreferences.getInstance()).getStringList('search_recent_anime')!;
    expect(saved, hasLength(2));
  });

  test('parallel reads share one load', () async {
    SharedPreferences.setMockInitialValues({
      'search_recent_anime': [json.encode(_anime(21, 'One Piece'))],
    });
    final history = SearchHistory.instance;
    await Future.wait(
        [history.load(), history.load(), history.addRecentAnime(Anime.fromMAlJson(_anime(1, 'Cowboy Bebop')))]);
    expect(history.recentAnime.map((a) => a.title), ['Cowboy Bebop', 'One Piece']);
  });
}
