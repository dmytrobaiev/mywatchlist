import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';
import 'package:mywatchlist/widgets/loading/skeletons.dart';

void main() {
  Widget themed(Brightness brightness, Widget child) {
    final scheme = ColorScheme.fromSeed(
      seedColor: Colors.indigo,
      brightness: brightness,
    );
    return MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        extensions: [
          AppColors.fromScheme(scheme),
        ],
      ),
      home: Scaffold(body: child),
    );
  }

  final presets = <String, Widget>{
    'SkeletonParagraph': const SkeletonParagraph(),
    'SkeletonScoreBars': const SkeletonScoreBars(),
    'SkeletonMediaRow': const SkeletonMediaRow(),
    'SkeletonStackRow': const SkeletonStackRow(),
    'SkeletonMediaList': const SkeletonMediaList(),
    'SkeletonMediaGrid': const SkeletonMediaGrid(),
    'SkeletonCastList': const SkeletonCastList(),
    'SkeletonCalendar': const SkeletonCalendar(),
    'SkeletonStudiosGrid': const SkeletonStudiosGrid(),
    'SkeletonDetailPage': const SkeletonDetailPage(),
    'SkeletonStackList': const SkeletonStackList(),
    'SkeletonRecommendationList': const SkeletonRecommendationList(),
  };

  for (final entry in presets.entries) {
    testWidgets('${entry.key} renders cleanly with a single ShimmerColor in light & dark themes',
        (tester) async {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(themed(brightness, entry.value));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(ShimmerColor), findsOneWidget,
            reason: '${entry.key} should use one shared ShimmerColor boundary');
        expect(tester.takeException(), isNull);
      }
    });
  }
}
