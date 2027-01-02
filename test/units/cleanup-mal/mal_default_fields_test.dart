import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/enums.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/services/api/MAL/mal_user.dart';
import 'package:mywatchlist/user/accounts/provider/account_manager_singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late List<Uri> requests;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AccountManagerSingleton().updateAccountType(AccountType.none);
    MalApi.clientId = 'cid';
    requests = [];
    MalApi.httpClient = MockClient((req) async {
      requests.add(req.url);
      return http.Response(jsonEncode({'data': [], 'paging': {}}), 200);
    });
  });

  tearDown(() => MalApi.httpClient = null);

  List<String> askedFields() =>
      requests.single.queryParameters['fields']!.split(',');

  test('a manga ranking asks for the chapter and volume totals', () async {
    await MalApi.getContentRankingResult(MangaRanking.all,
        category: 'manga');
    expect(requests.single.path, endsWith('/manga/ranking'));
    expect(askedFields(), containsAll(['num_chapters', 'num_volumes']));
  });

  test('an anime ranking keeps the anime fields', () async {
    await MalApi.getContentRankingResult(RankingType.ALL);
    expect(askedFields(), contains('num_episodes'));
    expect(askedFields(), isNot(contains('num_chapters')));
  });

  test('fields given by the caller are sent as is', () async {
    await MalApi.getContentRankingResult(MangaRanking.all,
        category: 'manga', fields: ['id', 'title']);
    expect(askedFields(), ['id', 'title']);
  });

  test('the user manga list asks for chapter totals, the anime list for episodes',
      () {
    final manga = MalUser.defaultListFields('manga');
    final anime = MalUser.defaultListFields('anime');
    expect(manga, allOf(contains('num_chapters'), contains('num_volumes')));
    expect(manga, isNot(contains('num_episodes')));
    expect(anime, contains('num_episodes'));
    expect(anime, isNot(contains('num_chapters')));
  });
}
