import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_host.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_parts.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_titles_sections.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_related_grid_screen.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/widgets/Simkl/detail/simkl_detail_widgets.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

import '../../helpers/no_network.dart';

/// Records the watch order opens; the franchise is "known" once [count] is set.
class _Host implements SimklDetailHost {
  int opened = 0;
  int? count;
  int? countAfterOpen;

  @override
  Future<void> openWatchOrder() async {
    opened++;
    if (countAfterOpen != null) count = countAfterOpen;
  }

  @override
  int? watchOrderCount() => count;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The Kimetsu record with [n] relations (no posters: no network).
SimklTitle _anime(int n) {
  final json = jsonDecode(File('test/units/simkl-media-page/fixtures/simkl_anime_831411.json').readAsStringSync())
      as Map<String, dynamic>;
  final base = (json['relations'] as List).first as Map<String, dynamic>;
  const words = ['sequel', 'prequel', 'side_story'];
  json['relations'] = [
    for (var i = 0; i < n; i++)
      {
        ...base,
        'title': 'Related $i',
        'en_title': 'Related $i',
        'poster': null,
        'fanart': null,
        'relation_type': words[i % words.length],
        'ids': {'simkl': 900000 + i, 'slug': 'related-$i'},
      },
  ];
  return SimklTitle.fromJson(json, kind: SimklKind.anime)!;
}

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  Future<void> pump(WidgetTester tester, SimklTitle title, _Host host) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final data = SimklDetailData(simklId: title.simklId, kind: SimklKind.anime, title: title, pageLoading: false);
    final section = simklRelatedSection(data, host)!;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: ListView(children: [SimklSectionFrame(section: section, isFirst: false)]),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the MAL header: "Related" and the "Watch order" text link, no icon buttons', (tester) async {
    final host = _Host()..countAfterOpen = 7;
    await pump(tester, _anime(3), host);

    expect(find.text(S.current.Dh_Tab_Related), findsOneWidget, reason: 'one title, from the section itself');
    expect(find.text(S.current.Rel_Watch_Order), findsOneWidget);
    expect(find.byIcon(Icons.format_list_numbered_rounded), findsNothing);
    expect(find.byIcon(Icons.account_tree_outlined), findsNothing);
    expect(find.byIcon(Icons.arrow_forward), findsNothing);
    expect(find.byType(IconButton), findsNothing);

    await tester.tap(find.text(S.current.Rel_Watch_Order));
    await tester.pumpAndSettle();
    expect(host.opened, 1);
    expect(find.text(S.current.Rel_Entries_Count(7)), findsOneWidget, reason: 'the franchise is known once walked');
    expect(find.text(S.current.Rel_Watch_Order), findsNothing);
  });

  testWidgets('"N entries" at once when the franchise is in memory', (tester) async {
    await pump(tester, _anime(2), _Host()..count = 12);
    expect(find.text(S.current.Rel_Entries_Count(12)), findsOneWidget);
  });

  testWidgets('a short row ends with "View All (N)" too: the full page is always reachable', (tester) async {
    await pump(tester, _anime(2), _Host());
    expect(find.text('Related 0'), findsOneWidget);
    expect(find.text('Related 1'), findsOneWidget);
    expect(find.text('${S.current.View_All} (2)'), findsOneWidget);

    await tester.drag(find.byType(Scrollable).last, const Offset(-600, 0)); // to the row's end
    await tester.pumpAndSettle();
    await tester.tap(find.text('${S.current.View_All} (2)'));
    await tester.pumpAndSettle();
    expect(tester.widget<SimklRelatedGridScreen>(find.byType(SimklRelatedGridScreen)).items, hasLength(2));
  });

  testWidgets('a long row: 12 cards, then "View All (N)", which opens every relation grouped by type', (tester) async {
    const n = SimklEntryCardRow.defaultMaxItems + 3;
    await pump(tester, _anime(n), _Host());

    final seeAll = find.byType(SimklSeeAllCard);
    await tester.scrollUntilVisible(seeAll, 300, scrollable: find.byType(Scrollable).last);
    expect(find.text('${S.current.View_All} ($n)'), findsOneWidget);
    expect(find.text('Related ${SimklEntryCardRow.defaultMaxItems}'), findsNothing,
        reason: 'the row draws at most 12 cards');

    await tester.tap(seeAll);
    await tester.pumpAndSettle();
    final grid = tester.widget<SimklRelatedGridScreen>(find.byType(SimklRelatedGridScreen));
    expect(grid.items, hasLength(n));
    expect(
      [for (final g in SimklRelatedGridScreen.groupsOf(grid.items)) g.$1],
      ['sequel', 'prequel', 'side_story'],
    );
    expect(grid.onOpenGraph, isNotNull, reason: 'MAL\'s grid keeps its graph button');
  });

  testWidgets('the other rows (no "View All" asked) draw every card', (tester) async {
    final row = SimklEntryCardRow(
      entries: [for (var i = 0; i < 20; i++) ListEntryView(id: i, category: 'anime', title: 'Title $i')],
      onOpen: (_) {},
    );
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: row)));
    expect(find.byType(SimklSeeAllCard), findsNothing);
  });
}
