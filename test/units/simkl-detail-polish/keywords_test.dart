import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_info_sections.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    forbidNetwork();
    SharedPreferences.setMockInitialValues({});
    await LanguageBloc.apply('en');
  });

  final keywords = [for (var i = 0; i < 30; i++) 'keyword $i', 'Revenge', 'revenge '];
  final tags = [for (var i = 0; i < 15; i++) 'tag $i', 'REVENGE'];
  SimklDetailData data() => SimklDetailData(
        simklId: 1,
        title: const SimklTitle(simklId: 1, title: 'Show', overview: 'A story.'),
        tmdb: SimklTmdbTitle(id: 2, isTv: true, title: 'Show', keywords: keywords),
        page: SimklTitlePage(tags: tags),
        state: SimklDetailLoadState.loaded,
        pageLoading: false,
      );

  test('keywords drop the ones the tags show, case-insensitively, and duplicates', () {
    final out = simklKeywordsBesideTags(keywords, tags);
    expect(out, hasLength(30));
    expect(out.any((k) => k.toLowerCase() == 'revenge'), isFalse);
    expect(simklKeywordsBesideTags(['A', 'a', ' b '], const []), ['A', 'b']);
  });

  testWidgets('the synopsis no longer shows the keywords', (tester) async {
    final section = simklSynopsisSection(data(), FakeHost())!;
    await pumpPage(tester, section.child);
    await tester.pump();
    expect(find.text(S.current.Skd_Keywords), findsNothing);
    expect(find.text('keyword 0'), findsNothing);
  });

  testWidgets('More info shows tags then keywords, 12 each, with Show more / Show less', (tester) async {
    await pumpPage(tester, SimklMoreInfo(data: data(), host: FakeHost()));
    final tagsLabel = tester.getTopLeft(find.text(S.current.Smp_Tags));
    final keywordsLabel = tester.getTopLeft(find.text(S.current.Skd_Keywords));
    expect(tagsLabel.dy, lessThan(keywordsLabel.dy));

    final keywordsBlock = find.byKey(const ValueKey('simkl-keywords'));
    expect(find.descendant(of: keywordsBlock, matching: find.byType(Chip)), findsNWidgets(12));
    expect(find.descendant(of: find.byKey(const ValueKey('simkl-tags')), matching: find.byType(Chip)),
        findsNWidgets(12));
    expect(find.text(S.current.Smp_Show_More), findsNWidgets(2));

    final more = find.descendant(of: keywordsBlock, matching: find.text(S.current.Smp_Show_More));
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pump();
    expect(find.descendant(of: keywordsBlock, matching: find.byType(Chip)), findsNWidgets(30));
    expect(find.descendant(of: keywordsBlock, matching: find.text(S.current.Smp_Show_Less)), findsOneWidget);
  });

  testWidgets('a short list has no toggle', (tester) async {
    await pumpPage(tester, SimklChipsBlock('Tags', const ['a', 'b']));
    expect(find.byType(Chip), findsNWidgets(2));
    expect(find.text(S.current.Smp_Show_More), findsNothing);
  });
}
