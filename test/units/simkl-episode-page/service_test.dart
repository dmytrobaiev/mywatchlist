import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';

import '../../helpers/no_network.dart';
import '../simkl-media-page/fakes.dart' show FakeSimklSite;
import 'parser_test.dart' show fixture;

void main() {
  setUpAll(forbidNetwork);

  const frierenUrl = 'https://simkl.com/anime/1990194/sousou-no-frieren/episode-5/';
  const gotUrl = 'https://simkl.com/tv/17465/game-of-thrones/season-1/episode-3/';

  test('the episode page URL: episode-{n} for an anime, season-{s}/episode-{n} for a show', () {
    expect(SimklDetailService.episodeUrl(1990194, 'sousou-no-frieren', const SimklEpisode(title: '', number: 5)),
        frierenUrl);
    expect(
        SimklDetailService.episodeUrl(
            17465, 'game-of-thrones', const SimklEpisode(title: '', season: 1, number: 3), SimklKind.tv),
        gotUrl);
    expect(
        SimklDetailService.episodeUrl(
            17465, 'game-of-thrones', const SimklEpisode(title: 'S', season: 0, number: 1, isSpecial: true), SimklKind.tv),
        'https://simkl.com/tv/17465/game-of-thrones');
  });

  test('an episode page is read once, then kept', () async {
    final site = FakeSimklSite(pages: {frierenUrl: () => fixture('simkl_episode_frieren_5.html')});
    final service = site.service();
    const ep = SimklEpisode(title: 'Episode 5', number: 5);
    final page = await service.episodePage(1990194, 'sousou-no-frieren', ep);
    expect(page?.title, 'Phantoms of the Dead');
    expect(page?.network, 'Nippon TV');
    final again = await service.episodePage(1990194, 'sousou-no-frieren', ep);
    expect(identical(page, again), isTrue);
    expect(site.pageCalls.map((u) => u.toString()), [frierenUrl]);
  });

  test('a show episode reads its season page', () async {
    final site = FakeSimklSite(pages: {gotUrl: () => fixture('simkl_episode_got_s1e3.html')});
    final page = await site
        .service()
        .episodePage(17465, 'game-of-thrones', const SimklEpisode(title: 'Lord Snow', season: 1, number: 3), kind: SimklKind.tv);
    expect(page?.rating, 'TV-MA');
    expect(site.pageCalls.single.toString(), gotUrl);
  });

  test('a special has no page of its own: nothing is asked', () async {
    final site = FakeSimklSite();
    final page = await site.service().episodePage(
        17465, 'game-of-thrones', const SimklEpisode(title: 'S', season: 0, number: 1, isSpecial: true),
        kind: SimklKind.tv);
    expect(page, isNull);
    expect(site.pageCalls, isEmpty);
  });
}
