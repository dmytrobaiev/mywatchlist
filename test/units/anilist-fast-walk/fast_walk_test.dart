import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/relations/anilist_relations_routes.dart';
import 'package:mywatchlist/screens/Anilist/relations/anilist_watch_order_screen.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_relations_service.dart';

import '../../helpers/no_network.dart';
import '../anilist-rework-relations/fakes.dart';

Map<String, Object?> _node(int id, {String type = 'ANIME', String format = 'TV', int year = 2010}) => {
      'id': id,
      'type': type,
      'format': format,
      'status': 'FINISHED',
      'episodes': type == 'ANIME' ? 12 : null,
      'chapters': type == 'MANGA' ? 40 : null,
      'duration': 24,
      'isAdult': false,
      'startDate': {'year': year, 'month': 1, 'day': 1},
      'title': {'romaji': 'Title $id', 'english': null, 'native': null},
      'coverImage': {'large': null},
    };

/// A big franchise (the shape of Fate's): the opened TV series 1 has 10 sequels, spin-offs
/// and alternatives (2..11); each of them has 4 side stories (100 + 10 * i + k), and each
/// side story a manga adaptation (1000 + its id): 51 anime and 40 manga.
({Map<int, Map<String, Object?>> media, Map<int, List<(String, int)>> relations}) bigFranchise({int sides = 4}) {
  final media = <int, Map<String, Object?>>{1: _node(1)};
  final relations = <int, List<(String, int)>>{1: []};
  const words = ['SEQUEL', 'SPIN_OFF', 'ALTERNATIVE', 'SIDE_STORY', 'PREQUEL'];
  for (var i = 2; i <= 11; i++) {
    media[i] = _node(i, year: 2010 + i);
    relations[1]!.add((words[i % words.length], i));
    relations[i] = [('PREQUEL', 1)];
    for (var k = 0; k < sides; k++) {
      final side = 100 + 10 * i + k;
      final manga = 1000 + side;
      media[side] = _node(side, format: 'OVA', year: 2010 + i);
      media[manga] = _node(manga, type: 'MANGA', format: 'MANGA', year: 2009);
      relations[i]!.add(('SIDE_STORY', side));
      relations[side] = [('PARENT', i), ('ADAPTATION', manga)];
      relations[manga] = [('SOURCE', side)];
    }
  }
  return (media: media, relations: relations);
}

/// Answers the relations query from [bigFranchise]; [failFrom] answers 500, [rateLimitFrom]
/// 429, from that 1-based request on.
class BigFranchiseAnilist {
  BigFranchiseAnilist({this.failFrom, this.rateLimitFrom, this.gate, int sides = 4}) : f = bigFranchise(sides: sides);

  /// Holds the answers after the first one until it completes.
  final Completer<void>? gate;

  final ({Map<int, Map<String, Object?>> media, Map<int, List<(String, int)>> relations}) f;
  final int? failFrom;
  final int? rateLimitFrom;
  final List<List<int>> requests = [];

  Future<http.Response?> send(String body, {required bool auth}) async {
    final decoded = jsonDecode(body) as Map;
    final query = decoded['query'] as String;
    expect(query, contains('Page(page: 1, perPage: 50)'));
    expect(query, isNot(contains('Media(id:')), reason: 'one root field: one rate-limit token');
    final ids = [for (final id in ((decoded['variables'] as Map)['ids'] as List)) id as int];
    expect(ids.length, lessThanOrEqualTo(50));
    requests.add(ids);
    await Future<void>.delayed(const Duration(milliseconds: 1));
    if (requests.length > 1 && gate != null) await gate!.future;
    if (rateLimitFrom != null && requests.length >= rateLimitFrom!) {
      return http.Response('{"errors":[{"message":"Too Many Requests","status":429}]}', 429,
          headers: {'retry-after': '30'});
    }
    if (failFrom != null && requests.length >= failFrom!) {
      return http.Response('{"errors":[{"message":"Internal Server Error","status":500}]}', 500);
    }
    final data = FakeAnilist.page(ids, deep: FakeAnilist.isDeep(query), media: f.media, relations: f.relations);
    return http.Response(jsonEncode({'data': data}), 200, headers: {'content-type': 'application/json'});
  }
}

AnilistRelationsService _service(BigFranchiseAnilist anilist, MemoryRelationsStore store, {int maxNodes = 120}) =>
    AnilistRelationsService(
      client: AnilistGraphql(sender: anilist.send),
      store: store,
      maxNodes: maxNodes,
      titleLang: () => 'romaji',
      adult: () => false,
      rootOf: (_) => null,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting();
  });

  testWidgets('the watch order shows the first rings while the rest loads', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await LanguageBloc.apply('en');
    final prefs = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(prefs.close);
    tester.view.physicalSize = const Size(400, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final gate = Completer<void>();
    // One side story each: every answer stays small enough to be decoded on the test isolate.
    final anilist = BigFranchiseAnilist(gate: gate, sides: 1);
    final service = _service(anilist, MemoryRelationsStore());
    final links = AnilistRelationsLinks(
      service: service,
      signedIn: () => false,
    );
    await tester.pumpWidget(BlocProvider.value(
      value: prefs,
      child: MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: AnilistWatchOrderScreen(mediaId: 1, title: 'Title 1', links: links),
      ),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(anilist.requests, hasLength(2), reason: 'the second answer is held');
    expect(find.text('Found 11 titles'), findsOneWidget, reason: 'the opened title and its 10 relations');
    expect(find.text('Title 2'), findsWidgets, reason: 'the first ring shows before the walk ends');

    gate.complete();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
    await tester.pumpAndSettle();
    expect(service.peek(1)?.complete, isTrue);
    expect(find.textContaining('Found '), findsNothing);
    expect(anilist.requests, hasLength(2));
    expect(find.text('Title 2'), findsWidgets);
  });

  test('a franchise of 91 titles in 2 requests, saved to disk', () async {
    final anilist = BigFranchiseAnilist();
    final store = MemoryRelationsStore();
    final graph = (await _service(anilist, store).load(1))!;
    expect(graph.nodes, hasLength(91));
    expect(graph.nodes.values.where((n) => n.kind == AnilistRelationKind.anime), hasLength(51));
    expect(graph.complete, isTrue);
    expect(anilist.requests, hasLength(lessThanOrEqualTo(3)));
    expect(anilist.requests, hasLength(2), reason: 'the opened title with two rings, then the 40 side stories');
    expect(anilist.requests[1], hasLength(40));
    expect(graph.edges.where((e) => e.relationType == 'adaptation'), hasLength(40));
    expect(store.rows.keys.where((k) => !k.contains(':alias:')), hasLength(1));
  });

  test('what is known shows after each answer, never as whole', () async {
    final anilist = BigFranchiseAnilist();
    final service = _service(anilist, MemoryRelationsStore());
    final live = service.liveOf(1);
    final seen = <AnilistFranchiseGraph>[];
    void listener() {
      if (live.value case final g?) seen.add(g);
    }

    live.addListener(listener);
    final graph = (await service.load(1))!;
    live.removeListener(listener);
    expect(seen, hasLength(1));
    expect(seen.single.inProgress, isTrue);
    expect(seen.single.complete, isFalse);
    expect(seen.single.nodes.keys, containsAll([1, 2, 11]), reason: 'the first ring shows after the first answer');
    expect(live.value, isNull, reason: 'over once the walk is done');
    expect(service.peek(1), same(graph));
  });

  test('a 429 or a failure past the first answer: shown, never saved', () async {
    for (final anilist in [BigFranchiseAnilist(rateLimitFrom: 2), BigFranchiseAnilist(failFrom: 2)]) {
      final store = MemoryRelationsStore();
      final graph = (await _service(anilist, store).load(1))!;
      expect(graph.complete, isFalse);
      expect(graph.rateLimited || graph.failed, isTrue);
      expect(graph.nodes.keys, containsAll([1, 2, 11]));
      expect(store.writes, 0);
    }
  });

  test('the node cap bounds the walk, not saved', () async {
    final anilist = BigFranchiseAnilist();
    final store = MemoryRelationsStore();
    final graph = (await _service(anilist, store, maxNodes: 21).load(1))!;
    expect(graph.bounded, isTrue);
    expect(anilist.requests.fold<int>(0, (n, r) => n + r.length), 21);
    expect(store.writes, 0);
  });
}
