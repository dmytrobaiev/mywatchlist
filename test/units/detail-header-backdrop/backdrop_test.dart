import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_screen.dart' show DetailCollapsedTitle;

Widget _bar(double current, {double min = 104, double max = 400}) => MaterialApp(
      theme: ThemeData(colorScheme: const ColorScheme.dark(surface: Colors.black)),
      home: Scaffold(
        body: FlexibleSpaceBar.createSettings(
          currentExtent: current,
          minExtent: min,
          maxExtent: max,
          child: const Align(
            alignment: Alignment.topCenter,
            child: DetailCollapsedTitle(title: 'Frieren'),
          ),
        ),
      ),
    );

void main() {
  testWidgets('DetailCollapsedTitle is hidden while expanded and fades in once collapsed',
      (tester) async {
    await tester.pumpWidget(_bar(400));
    expect(tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity, 0.0);

    await tester.pumpWidget(_bar(116));
    expect(tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity, 1.0);
    expect(find.text('Frieren'), findsOneWidget);
  });
}
