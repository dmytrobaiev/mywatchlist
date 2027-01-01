import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_host.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart' show SimklNextToWatch;
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';

/// A host that records the URLs the sections open.
class FakeHost implements SimklDetailHost {
  final opened = <String>[];

  @override
  SimklDetailService get service => throw UnimplementedError();
  @override
  SimklTmdbClient get tmdbClient => throw UnimplementedError();
  @override
  DateTime now() => DateTime.utc(2026, 10, 28, 12);
  @override
  bool get marking => false;
  @override
  bool get checkingIn => false;
  @override
  int get forumsGeneration => 0;
  @override
  SimklNextToWatch? nextToWatch(int simklId) => null;
  @override
  void openUrl(String url, {bool external = false}) => opened.add(url);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Pumps [child] in a scrolling page of the given [brightness].
Future<void> pumpPage(WidgetTester tester, Widget child, {Brightness brightness = Brightness.light}) {
  return tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true, brightness: brightness),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ));
}
