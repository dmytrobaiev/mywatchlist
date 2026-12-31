import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../user-list-mal/fixtures.dart';

void main() {
  testWidgets('a paged tab asks the next page only when its end is near', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cache = ListStatusCache(saveDelay: const Duration(days: 1));
    final adapter = FakeListAdapter([
      for (var i = 1; i <= 700; i++)
        entry(i, title: 'T$i', updatedAt: DateTime(2026, 1, 1).add(Duration(hours: 700 - i))),
    ]);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: UserListView(
          adapter: adapter,
          cache: cache,
          titleBuilder: (context, categorySwitch) => categorySwitch,
        ),
      ),
    ));
    // The footer's spinner turns while more pages exist: no settle.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final pages = adapter.calls.where((c) => c.status == null).toList();
    expect(pages.map((c) => c.offset), [0], reason: 'nothing scrolled: one page');

    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -100000));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(adapter.calls.where((c) => c.status == null).map((c) => c.offset), [0, 300]);
    cache.resetForTest();
    cache.dispose();
  });
}
