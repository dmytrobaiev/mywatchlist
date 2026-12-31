import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/widgets/calendar/calendar_cubit.dart';

void main() {
  tearDown(CalendarCovers.resetForTest);

  test('reads each missing cover once and keeps it for the session', () async {
    final asked = <int>[];
    CalendarCovers.fetch = (id) async {
      asked.add(id);
      return id == 1 ? 'https://cdn.myanimelist.net/1.jpg' : null;
    };
    expect(await CalendarCovers.fill([1, 2, 1]), isTrue);
    expect(CalendarCovers.of(1), 'https://cdn.myanimelist.net/1.jpg');
    expect(CalendarCovers.of(2), isNull);
    expect(await CalendarCovers.fill([1]), isFalse, reason: 'already known');
    expect(asked, [1, 2]);
  });

  test('a failing read leaves the cover empty', () async {
    CalendarCovers.fetch = (id) async => throw Exception('offline');
    expect(await CalendarCovers.fill([5]), isFalse);
    expect(CalendarCovers.of(5), isNull);
  });
}
