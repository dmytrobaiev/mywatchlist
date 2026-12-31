import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_episode.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/episodes_page.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_conversations.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_messages_api.dart';
import 'package:mywatchlist/data/services/notifications/mal_hub_poller.dart';
import 'package:mywatchlist/ui/features/home/widgets/maintenance_notice.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Boxes extends MalMessagesApi {
  MalMessagesPage page = const MalMessagesPage([
    MalMessage(id: 1, counterpart: 'Ren_99', subject: 'Hi', isRead: true),
  ]);
  int sentReads = 0;

  @override
  Future<MalMessagesPage> inbox({int offset = 0}) async => page;

  @override
  Future<MalMessagesPage> sent({int offset = 0}) async {
    sentReads++;
    return const MalMessagesPage([]);
  }

  @override
  void prefetchPictures(Iterable<MalMessage> messages) {}
}

void main() {
  setUpAll(() => S.load(const Locale('en')));
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  test('the sent box is read again only when the inbox moved', () async {
    final api = _Boxes();
    final watcher = MalMessagesWatcher(api: api, mayNotify: () => false, canRead: () => true);
    await watcher.check();
    await watcher.check();
    expect(api.sentReads, 1);
    api.page = const MalMessagesPage([
      MalMessage(id: 2, counterpart: 'Ren_99', subject: 'Re: Hi', isRead: false),
      MalMessage(id: 1, counterpart: 'Ren_99', subject: 'Hi', isRead: true),
    ]);
    await watcher.check();
    expect(api.sentReads, 2);
  });

  test('the sent box is read when no conversations are kept', () async {
    final api = _Boxes();
    final watcher = MalMessagesWatcher(api: api, mayNotify: () => false, canRead: () => true);
    await watcher.check();
    expect(api.sentReads, 1);
    MalConversationsCache.clear();
    await watcher.check();
    expect(api.sentReads, 2);
    await watcher.check();
    expect(api.sentReads, 2);
  });

  group('episodes', () {
    final body = File('test/units/mal-episodes/episode_list.html').readAsStringSync();
    tearDown(MalEpisodesPage.reset);

    test('a single Tenrai/Jikan call serves both title-only and full episode list requests',
        () async {
      var mal = 0, jikan = 0;
      MalEpisodesPage.parseInline = true;
      MalEpisodesPage.fetch = (_) async {
        mal++;
        return body;
      };
      MalEpisodesPage.jikanPage = (a, b) async {
        jikan++;
        return [
          AnimeEpisode(malId: 1, title: 'One', filler: false, recap: false),
          AnimeEpisode(malId: 2, title: 'Two', filler: true, recap: false),
        ];
      };
      final titles = await MalEpisodesPage.load(1, flags: false);
      expect(titles.episodes[1].filler, isTrue);
      expect((mal, jikan), (0, 1));
      final full = await MalEpisodesPage.load(1);
      expect(full.episodes[1].filler, isTrue);
      expect((mal, jikan), (0, 1));
      await MalEpisodesPage.load(1, flags: false);
      expect((mal, jikan), (0, 1));
    });

    test('two callers at once share the requests', () async {
      var mal = 0;
      MalEpisodesPage.parseInline = true;
      MalEpisodesPage.fetch = (_) async {
        mal++;
        return body;
      };
      MalEpisodesPage.jikanPage = (a, b) async => const [];
      await Future.wait([MalEpisodesPage.load(1), MalEpisodesPage.load(1)]);
      expect(mal, 1);
    });
  });

  testWidgets('the maintenance probe runs at most every 30 minutes', (tester) async {
    resetMalMaintenanceNoticeForTest();
    var probes = 0;
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    })));
    await checkMalMaintenance(context, probe: () async {
      probes++;
      return false;
    });
    await checkMalMaintenance(context, probe: () async {
      probes++;
      return false;
    });
    expect(probes, 1);
    resetMalMaintenanceNoticeForTest();
  });
}
