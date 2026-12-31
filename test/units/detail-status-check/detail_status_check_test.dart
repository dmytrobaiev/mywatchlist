import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_memory.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/data/services/auth/mal_authresp.dart';
import 'package:mywatchlist/data/services/auth/retry_policy.dart';
import 'package:mywatchlist/data/services/user/accounts/provider/account_manager_singleton.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/data/services/user/user_mal_v2.dart';

MyListStatus _entry(String status, String updatedAt) =>
    MyListStatus.fromJson({'status': status, 'score': 0, 'num_episodes_watched': 5, 'updated_at': updatedAt});

void main() {
  group('the list entry alone', () {
    final user = UserMalV2.instance;
    final requests = <Uri>[];
    late String answer;

    setUp(() {
      Preferences.reset();
      requests.clear();
      dotenv.testLoad(fileInput: 'MAL_CLIENT_ID=cid\nMAL_CLIENT_SECRET=sec');
      FlutterSecureStorage.setMockInitialValues({});
      MalApi.clientId = 'cid';
      AccountManagerSingleton().updateAccountType(AccountType.myanimelist);
      user.setAuthResponse(AuthResponse(
        accessToken: 'T',
        refreshToken: 'R',
        expiresIn: 3600,
        createdTime: DateTime.now(),
      ));
      final client = MockClient((req) async {
        requests.add(req.url);
        return http.Response(answer, 200);
      });
      user.clientFactory = () => client;
      user.retryPolicy = RetryPolicy(sleep: (_) async {});
      MalApi.httpClient = client;
    });

    tearDown(() {
      user.clientFactory = http.Client.new;
      user.retryPolicy = const RetryPolicy();
      MalApi.httpClient = null;
      AccountManagerSingleton().updateAccountType(AccountType.none);
    });

    test('asks only my_list_status and reads it', () async {
      answer = jsonEncode({
        'id': 21,
        'my_list_status': {
          'status': 'completed',
          'score': 8,
          'num_episodes_watched': 12,
          'is_rewatching': false,
          'updated_at': '2026-12-10T08:00:00+00:00',
        },
      });
      final entry = await MalApi().getListEntry('anime', 21);
      expect(entry!.status, 'completed');
      expect(entry.numEpisodesWatched, 12);
      final fields = requests.single.queryParameters['fields']!;
      expect(fields, startsWith('my_list_status{status,score,num_episodes_watched'));
      expect(fields, isNot(contains('synopsis')));
      expect(requests.single.path, endsWith('/anime/21'));
    });

    test('a title out of the list has no entry; manga asks chapters', () async {
      answer = jsonEncode({'id': 2});
      expect(await MalApi().getListEntry('manga', 2), isNull);
      expect(requests.single.path, endsWith('/manga/2'));
      expect(requests.single.queryParameters['fields'], contains('num_chapters_read'));
    });
  });

  test('the details are read again only when the entry changed', () {
    final onHold = _entry('on_hold', '2026-12-10T08:00:00+00:00');
    expect(DetailMemory.entryChanged(onHold, _entry('on_hold', '2026-12-10T08:00:00+00:00')), isFalse);
    expect(DetailMemory.entryChanged(onHold, _entry('completed', '2026-12-10T09:00:00+00:00')), isTrue);
    expect(DetailMemory.entryChanged(onHold, _entry('on_hold', '2026-12-10T09:00:00+00:00')), isTrue,
        reason: 'score or episodes changed on another device');
    expect(DetailMemory.entryChanged(onHold, null), isTrue, reason: 'removed from the list');
    expect(DetailMemory.entryChanged(null, onHold), isTrue, reason: 'added');
    expect(DetailMemory.entryChanged(null, null), isFalse);
  });
}
