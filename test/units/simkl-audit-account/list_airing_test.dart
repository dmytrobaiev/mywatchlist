import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_user_list_adapter.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

import '../simkl-pages/fakes.dart';

/// Counts every load of the shared (LiveChart / AniList) schedule.
class _CountingSchedule extends AiringSchedule {
  _CountingSchedule() : super(fetcher: ({required bool fromCache}) async => const []);
  int loads = 0;
  final requested = <int?>[];

  @override
  Future<void> ensureLoaded({bool refresh = false, DateTime? now}) {
    loads++;
    return super.ensureLoaded(refresh: refresh, now: now);
  }

  @override
  void request(int? malId) => requested.add(malId);
}

void main() {
  setUpAll(() async {
    await S.load(const Locale('en'));
    await initializeDateFormatting();
  });

  final now = DateTime.utc(2026, 10, 27, 12);

  FakeSimkl server() => FakeSimkl((r) {
        if (r.url.path == '/sync/all-items/anime') {
          return FakeSimkl.json({
            'anime': [
              simklItem(id: 1, mal: 101, watched: 3, total: 12, notAired: 8),
              simklItem(id: 2, mal: 102, status: 'completed', watched: 12),
            ],
          });
        }
        if (r.url.path == '/sync/all-items/shows') {
          return FakeSimkl.json({
            'shows': [simklItem(id: 7, watched: 20, total: 30, notAired: 10)],
          });
        }
        return FakeSimkl.json({});
      });

  group('Simkl list airing (H1)', () {
    test('rows take the episode and time from Simkl calendars, TV shows too', () async {
      final fake = server();
      final asked = <SimklKind>[];
      final adapter = SimklUserListAdapter(
        serviceOf: (kind) => SimklListService(kind: kind, client: fake.client, owner: () => 'me'),
        owner: () => 'me',
        now: () => now,
        scheduleOf: (kind) async {
          asked.add(kind);
          return [
            if (kind == SimklKind.anime)
              SimklMedia(simklId: 1, title: 'A', episode: 4, airDate: DateTime.utc(2026, 10, 28, 15)),
            if (kind == SimklKind.tv)
              SimklMedia(simklId: 7, kind: SimklKind.tv, title: 'S', season: 2, episode: 5,
                  airDate: DateTime.utc(2026, 10, 29, 1)),
          ];
        },
      );
      final anime = (await adapter.fetch(category: 'anime', status: null, offset: 0, limit: 100)).entries;
      final airing = anime.firstWhere((e) => e.id == 1);
      expect(airing.ownSchedule, isTrue);
      expect(airing.upcomingAiring(now), DateTime.utc(2026, 10, 28, 15));
      expect(airing.releasedCount(now), 3);
      expect(airing.unseenCount(now), 0);
      expect(anime.every((e) => e.ownSchedule), isTrue);

      final tv = (await adapter.fetch(category: 'tv', status: null, offset: 0, limit: 100)).entries.single;
      expect(tv.upcomingAiring(now), DateTime.utc(2026, 10, 29, 1));
      expect(tv.nextEpisode, isNull, reason: 'a show numbers its episodes inside the season');
      expect(asked, [SimklKind.anime, SimklKind.tv]);
    });

    test('the joined list is reused while the list and the calendar are the same', () async {
      final fake = server();
      final calendar = [
        SimklMedia(simklId: 1, title: 'A', episode: 4, airDate: DateTime.utc(2026, 10, 28, 15)),
      ];
      final adapter = SimklUserListAdapter(
        service: SimklListService(client: fake.client, owner: () => 'me'),
        owner: () => 'me',
        now: () => now,
        schedule: () async => calendar,
      );
      final a = await adapter.fetch(category: 'anime', status: null, offset: 0, limit: 100);
      final b = await adapter.fetch(category: 'anime', status: ListEntryStatus.current, offset: 0, limit: 100);
      expect(identical(a.entries.firstWhere((e) => e.id == 1), b.entries.single), isTrue);
    });

    test('a write keeps the row airing', () {
      final row = simklWithAiring(
        const [ListEntryView(id: 1, category: 'anime', title: 'A', progress: 3, status: ListEntryStatus.current)],
        [SimklMedia(simklId: 1, title: 'A', episode: 4, airDate: DateTime.utc(2026, 10, 28, 15))],
        now,
      ).single;
      const saved = ListEntryView(id: 1, category: 'anime', title: 'A', progress: 4, status: ListEntryStatus.current);
      final kept = simklKeepAiring(saved, row);
      expect(kept.ownSchedule, isTrue);
      expect(kept.progress, 4);
      expect(kept.upcomingAiring(now), DateTime.utc(2026, 10, 28, 15));
      expect(row.copyWith(progress: 5).ownSchedule, isTrue);
    });

    testWidgets('a Simkl row never loads the LiveChart / AniList schedule; a MAL row still does',
        (tester) async {
      final previous = AiringSchedule.instance;
      final counting = _CountingSchedule();
      AiringSchedule.instance = counting;
      addTearDown(() => AiringSchedule.instance = previous);
      final simkl = simklWithAiring(
        const [
          ListEntryView(id: 1, malId: 101, category: 'anime', title: 'A', progress: 3, total: 12,
              status: ListEntryStatus.current, releaseState: ReleaseState.releasing),
        ],
        [SimklMedia(simklId: 1, title: 'A', episode: 4, airDate: DateTime.now().toUtc().add(const Duration(days: 1)))],
        DateTime.now(),
      ).single;
      const mal = ListEntryView(id: 5, malId: 5, category: 'anime', title: 'M', progress: 1, total: 12,
          status: ListEntryStatus.current, releaseState: ReleaseState.releasing);
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: null,
        onStep: null,
        canStep: (_) => false,
        busy: ValueNotifier(const <int>{}),
      );
      Future<void> pump(ListEntryView e) async {
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: Scaffold(
            body: ListView(
              itemExtent: listRowExtent(DisplaySubType.spacious),
              children: [
                EntryListTile(
                  key: ValueKey(e.id),
                  entry: e,
                  subType: DisplaySubType.spacious,
                  actions: actions,
                  style: const EntryCardStyle(newComfortableGrid: false),
                  now: DateTime.now(),
                  locale: 'en',
                ),
              ],
            ),
          ),
        ));
        await tester.pump();
      }

      await pump(simkl);
      expect(counting.loads, 0);
      expect(counting.requested, isEmpty);
      expect(find.textContaining('Ep. 4'), findsOneWidget);

      await pump(mal);
      expect(counting.loads, greaterThan(0), reason: 'MAL behaviour is unchanged');
    });
  });
}
