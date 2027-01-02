import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/header/simkl_detail_header.dart' show simklNextAiring;
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_episodes_sections.dart' show SimklSeasonCard;
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';
import 'package:mywatchlist/widgets/Simkl/detail/simkl_detail_widgets.dart' show SimklLazyLoad;
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_sections.dart' show simklCompactReviewText, simklCompactReviewLength;

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
    Intl.defaultLocale = 'en';
    await S.load(const Locale('en'));
  });

  SimklDetailData show(DateTime airDate) => SimklDetailData(
        simklId: 1,
        kind: SimklKind.tv,
        tmdb: SimklTmdbTitle(
          id: 1,
          isTv: true,
          title: 'Show',
          nextEpisode: SimklTmdbEpisodeRef(season: 2, number: 5, airDate: airDate),
        ),
      );

  test("D5: TMDB's date-only air date is the local calendar day", () {
    final air = DateTime.parse('2027-01-05'); // how the model parses `air_date`
    final now = DateTime(2027, 1, 4, 12);
    expect(simklNextAiring(show(air), now), 'S2E5 · ${SimklFormat.countdown(DateTime(2027, 1, 5), now)}');
    expect(DateTime(2027, 1, 5).difference(now).inHours, 12);
    // Aired today: the day itself, whatever the time zone.
    expect(simklNextAiring(show(air), DateTime(2027, 1, 5, 20)), 'S2E5 · Jan 5, 2027');
  });

  test('D12: siteDate reads each text once and keeps the misses', () {
    expect(SimklFormat.siteDate('March 13, 2024'), 'Mar 13, 2024');
    expect(SimklFormat.siteDate('23:49 July 1, 2024'), 'Jul 1, 2024 23:49');
    expect(SimklFormat.siteDate('Jan 5, 2027'), 'Jan 5, 2027');
    expect(SimklFormat.siteDate('5 janv. 2027'), isNull);
    expect(SimklFormat.siteDate('5 janv. 2027'), isNull);
    expect(SimklFormat.siteDate('March 13, 2024'), 'Mar 13, 2024');
  });

  test('D11: a compact review card lays out only the start of a long review', () {
    expect(simklCompactReviewText('short'), 'short');
    final long = 'x' * 20000;
    expect(simklCompactReviewText(long).length, simklCompactReviewLength);
  });

  testWidgets('D15: a season without a name is named in the app language', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SimklSeasonCard(season: const SimklTmdbSeasonSummary(number: 3, name: ''), onTap: () {}),
      ),
    ));
    expect(find.text(S.current.Sks_Season_Number(3)), findsOneWidget);
  });

  testWidgets('D4: a lazy block already loaded shows at once, without loading again', (tester) async {
    var loads = 0;
    Widget block(List<String>? known) => MaterialApp(
          home: SimklLazyLoad<List<String>>(
            initial: () => known,
            load: () async {
              loads++;
              return ['loaded'];
            },
            builder: (context, v, done) => Text(done ? (v ?? const ['none']).join() : 'skeleton'),
          ),
        );
    await tester.pumpWidget(block(['kept']));
    expect(find.text('kept'), findsOneWidget, reason: 'the first frame already has the value');
    expect(loads, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(block(null));
    expect(find.text('skeleton'), findsOneWidget);
    await tester.pump();
    expect(find.text('loaded'), findsOneWidget);
    expect(loads, 1);
  });
}
