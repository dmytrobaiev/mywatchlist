import 'package:flutter_test/flutter_test.dart';
import 'package:mwl_commons/mwl_commons.dart' show PathMatcher;
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_memory.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mwl_api/cache/cache_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

MalAnime _anime(int id) => MalAnime.fromJson({'id': id, 'title': 'Anime $id'});

void main() {
  late ListStatusCache cache;
  late DateTime now;
  late DetailMemory memory;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    cache = ListStatusCache(saveDelay: const Duration(days: 1));
    await cache.ensureLoaded();
    now = DateTime(2026, 12, 9, 12);
    memory = DetailMemory(cache: cache, clock: () => now, capacity: 2);
  });
  tearDown(() {
    cache.resetForTest();
    cache.dispose();
  });

  test('a page opened again is shown and not asked while young', () {
    memory.write('anime', 1, _anime(1));
    expect(memory.read('anime', 1)?.title, 'Anime 1');
    expect(memory.isFresh('anime', 1), isTrue);
    now = now.add(const Duration(minutes: 11));
    expect(memory.isFresh('anime', 1), isFalse);
    expect(memory.read('anime', 1), isNotNull, reason: 'still shown while MAL answers');
  });

  test('an edit of the list entry makes it asked again', () {
    memory.write('anime', 1, _anime(1));
    cache.put(1, const CachedListStatus(status: 'watching', progress: 3));
    expect(memory.isFresh('anime', 1), isFalse);
  });

  test('only the most recent pages are kept', () {
    memory.write('anime', 1, _anime(1));
    memory.write('anime', 2, _anime(2));
    memory.read('anime', 1);
    memory.write('manga', 3, _anime(3));
    expect(memory.read('anime', 2), isNull);
    expect(memory.read('anime', 1), isNotNull);
    expect(memory.read('anime', 3), isNull, reason: 'anime and manga ids differ');
  });

  test('the in-app backend keeps a page-only answer', () async {
    final manager = CacheManager();
    final matcher = PathMatcher('anime/*id', (a, b, c) async => {}, ['api']);
    var calls = 0;
    Future<Map<String, dynamic>> page() async {
      calls++;
      return {'html': {'title': 'x'}};
    }

    final uri = Uri.parse('http://0.0.0.0:8080/anime/1?htmlOnly=true&fromCache=true');
    await manager.getCachedResult(uri, matcher, orElse: page, mandatoryFields: const ['html']);
    await manager.getCachedResult(uri, matcher, orElse: page, mandatoryFields: const ['html']);
    expect(calls, 1);
  });
}
