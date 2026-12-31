import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_memory.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/cache/navigation_memory.dart';
import 'package:mywatchlist/data/cache/session_memo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('after a stay in the background', () {
    late DateTime now;
    late int clears;
    late NavigationMemory memory;
    setUp(() {
      now = DateTime(2026, 12, 10, 8);
      clears = 0;
      memory = NavigationMemory(clock: () => now, clear: () => clears++);
    });

    void leave() => memory.didChangeAppLifecycleState(AppLifecycleState.paused);
    void back() => memory.didChangeAppLifecycleState(AppLifecycleState.resumed);

    test('15 minutes or more: what browsing kept is let go', () {
      leave();
      now = now.add(const Duration(minutes: 15));
      back();
      expect(clears, 1);
    });

    test('a short stay keeps it', () {
      leave();
      now = now.add(const Duration(minutes: 14, seconds: 59));
      back();
      expect(clears, 0);
    });

    test('the stay counts from the first step out (hidden, then paused)', () {
      memory.didChangeAppLifecycleState(AppLifecycleState.inactive);
      memory.didChangeAppLifecycleState(AppLifecycleState.hidden);
      now = now.add(const Duration(minutes: 10));
      leave();
      now = now.add(const Duration(minutes: 5));
      back();
      expect(clears, 1);
    });

    test('a pull of the notification shade (inactive only) never clears', () {
      memory.didChangeAppLifecycleState(AppLifecycleState.inactive);
      now = now.add(const Duration(hours: 1));
      back();
      expect(clears, 0);
    });

    test('each stay is measured on its own', () {
      leave();
      now = now.add(const Duration(minutes: 20));
      back();
      now = now.add(const Duration(minutes: 30)); // in front all this time
      leave();
      now = now.add(const Duration(minutes: 1));
      back();
      expect(clears, 1);
    });
  });

  test('clearAll empties the session memos, the title pages and the decoded pictures', () {
    final memo = SessionMemo<int>(keepFor: const Duration(hours: 1));
    memo.get('k', () async => 1);
    DetailMemory.instance.write('anime', 1, MalAnime.fromJson({'id': 1, 'title': 'A'}));
    final images = PaintingBinding.instance.imageCache;

    NavigationMemory.clearAll();

    expect(memo.peek('k'), isNull);
    expect(DetailMemory.instance.read('anime', 1), isNull);
    expect(images.currentSize, 0);
  });
}
