import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/enums.dart' show SeasonType;
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/notifications/notification_service.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/current_season.dart';

AiringCandidate _c(int id, String status) =>
    AiringCandidate(malId: id, title: 'T$id', status: status);

void main() {
  group('CurrentSeason (#528)', () {
    late int calls;
    setUp(() {
      calls = 0;
      CurrentSeason.clear();
      CurrentSeason.fetch = (SeasonType season, int year) async {
        calls++;
        return {1: Anime(id: 1, title: 'A', imageUrl: '', score: 0, members: 0)};
      };
    });

    test('the calendar and the widgets share one request', () async {
      final both = await Future.wait([CurrentSeason.load(), CurrentSeason.load()]);
      await CurrentSeason.load();
      expect(calls, 1);
      expect(both.first.keys, [1]);
    });

    test('a pull to refresh asks again', () async {
      await CurrentSeason.load();
      await CurrentSeason.load(force: true);
      expect(calls, 2);
    });

    test('a failed request is not kept', () async {
      CurrentSeason.fetch = (_, __) async {
        calls++;
        throw Exception('MAL down');
      };
      await expectLater(CurrentSeason.load(), throwsException);
      await expectLater(CurrentSeason.load(), throwsException);
      expect(calls, 2);
    });
  });

  group('followListCache (#527)', () {
    final kept = (
      candidates: [_c(1, 'watching'), _c(2, 'plan_to_watch'), _c(3, 'watching')],
      listed: {1, 2, 3, 4}, // 4: a finished show, listed but not a candidate
    );

    test('nothing new: the kept lists answer, with the statuses the app knows', () {
      final result = NotificationService.followListCache(
          kept, {1: 'plan_to_watch', 2: 'plan_to_watch', 3: 'completed', 4: 'watching', 9: 'dropped'})!;
      expect([for (final c in result) (c.malId, c.status)], [(1, 'plan_to_watch'), (2, 'plan_to_watch')]);
    });

    test('a title the app does not know keeps its status', () {
      final result = NotificationService.followListCache(kept, const {})!;
      expect(result.map((c) => c.malId), [1, 2, 3]);
    });

    test('an id still missing after a fresh read is ignored, a newer one is not', () {
      final missing = NotificationService.missingFrom(kept, {5: 'plan_to_watch', 1: 'watching'}).toSet();
      expect(missing, {5});
      expect(NotificationService.followListCache(kept, {5: 'plan_to_watch'}, ignore: missing), isNotNull);
      expect(
          NotificationService.followListCache(kept, {5: 'plan_to_watch', 6: 'watching'}, ignore: missing),
          isNull);
    });

    test('a new Watching or Plan to Watch title means asking MAL again', () {
      expect(NotificationService.followListCache(kept, {5: 'watching'}), isNull);
      expect(NotificationService.followListCache(kept, {6: 'plan_to_watch'}), isNull);
    });
  });
}
