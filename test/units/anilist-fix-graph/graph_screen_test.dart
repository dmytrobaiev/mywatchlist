import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphview/GraphView.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/relations/anilist_relation_graph_screen.dart';
import 'package:mywatchlist/screens/Anilist/relations/anilist_relations_routes.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_relations_service.dart';
import 'package:mywatchlist/user/language/language_bloc.dart';
import 'package:mywatchlist/widgets/Anilist/relations/anilist_graph_node.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import 'fixture.dart';

/// A phone's screen (Xiaomi 21061119BI: 1080 × 2400 px at 2.75).
const Size _phone = Size(1080, 2400);
const double _dpr = 2.75;

/// Set `ALFG_DUMP=/some/dir` to write what the screen shows as PNG (with real fonts).
final String? _dumpDir = Platform.environment['ALFG_DUMP'];

Future<void> _loadFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/flutter';
  final dir = '$flutterRoot/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final f in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
    final file = File('$dir/$f');
    if (file.existsSync()) roboto.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await roboto.load();
  final icons = File('$dir/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  }
}

Future<AnilistRelationsService> _pump(WidgetTester tester, {Size size = _phone}) async {
  SharedPreferences.setMockInitialValues({});
  await LanguageBloc.apply('en');
  final service = fixtureService(FixtureAnilist(hamefuraMedia()));
  await tester.runAsync(() => service.load(hamefuraTv));
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = _dpr;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(fontFamily: _dumpDir == null ? null : 'Roboto'),
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.delegate.supportedLocales,
    home: AnilistRelationGraphScreen(
      mediaId: hamefuraTv,
      title: 'Hamefura',
      statuses: AnilistListStatuses.empty,
      links: AnilistRelationsLinks(service: service, signedIn: () => false),
    ),
  ));
  await tester.pumpAndSettle();
  return service;
}

Future<void> _dump(WidgetTester tester, String name) async {
  final dir = _dumpDir;
  if (dir == null) return;
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & _phone, pixelRatio: 0.5);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

/// The whole graph as the share button captures it.
Future<void> _dumpGraph(WidgetTester tester, String name) async {
  final dir = _dumpDir;
  if (dir == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.ancestor(of: find.byType(GraphView), matching: find.byType(RepaintBoundary)).first);
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    forbidNetwork();
    if (_dumpDir != null) await _loadFonts();
  });

  testWidgets('the Hamefura graph opens on screen', (tester) async {
    await _pump(tester);
    await _dump(tester, 'hamefura_open');
    await _dumpGraph(tester, 'hamefura_graph');
    if (_dumpDir != null) {
      for (final e in find.byType(AnilistGraphNode).evaluate()) {
        final w = e.widget as AnilistGraphNode;
        // ignore: avoid_print
        print('${w.node.id} ${w.node.title.substring(0, 12)} ${tester.getRect(find.byWidget(w))}');
      }
    }
    final nodes = find.byType(AnilistGraphNode);
    expect(nodes, findsNWidgets(10));

    // Every edge joins two drawn titles; a tree lays out with no reversed edge nor bend
    // (the "line to nothing" of a long edge).
    final view = tester.widget<GraphView>(find.byType(GraphView));
    final ids = {for (final e in nodes.evaluate()) (e.widget as AnilistGraphNode).node.id};
    expect(ids.length, 10);
    expect(view.graph.edges, hasLength(9));
    for (final edge in view.graph.edges) {
      expect(ids, contains(edge.source.key?.value));
      expect(ids, contains(edge.destination.key?.value));
    }
    final algorithm = view.algorithm as SugiyamaAlgorithm;
    expect(algorithm.nodeData.values.where((d) => d.isDummy || d.reversed.isNotEmpty), isEmpty);

    // The view opens on the graph: readable scale, every title's row on screen, the graph
    // across the whole width (no empty band), the opened title visible.
    final body = tester.getRect(find.byType(InteractiveViewer));
    final rects = [for (final e in nodes.evaluate()) tester.getRect(find.byWidget(e.widget))];
    final scale = rects.first.width / kAnilistGraphNodeSize.width;
    expect(scale, inInclusiveRange(0.6 - 1e-6, 0.8 + 1e-6));
    final union = rects.reduce((a, b) => a.expandToInclude(b));
    const pad = 40.0;
    expect(union.top, greaterThanOrEqualTo(body.top));
    expect(union.bottom, lessThanOrEqualTo(body.bottom));
    // Vertically centered: the empty bands above and below match.
    expect((union.top - body.top) - (body.bottom - union.bottom), closeTo(0, 1));
    if (union.width + 2 * pad * scale > body.width) {
      expect(union.left - pad * scale, lessThanOrEqualTo(body.left + 0.5));
      expect(union.right + pad * scale, greaterThanOrEqualTo(body.right - 0.5));
    }
    final opened = tester.getRect(find.byWidgetPredicate(
        (w) => w is AnilistGraphNode && w.node.id == hamefuraTv));
    expect(body.contains(opened.topLeft) && body.contains(opened.bottomRight), isTrue);
  });

  testWidgets('the graph fits whole when it is small enough', (tester) async {
    await _pump(tester, size: const Size(2400, 2400));
    final nodes = find.byType(AnilistGraphNode);
    final body = tester.getRect(find.byType(InteractiveViewer));
    for (final e in nodes.evaluate()) {
      final r = tester.getRect(find.byWidget(e.widget));
      expect(body.contains(r.topLeft) && body.contains(r.bottomRight), isTrue, reason: '$r in $body');
    }
  });
}
