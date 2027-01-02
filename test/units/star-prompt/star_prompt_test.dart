import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/star_prompt/star_prompt.dart';
import 'package:mywatchlist/services/star_prompt/star_prompt_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  late DateTime now;

  StarPrompt prompt() => StarPrompt(prefs, now: () => now);

  /// Opens the app on [days] distinct days, one day apart, starting at [now].
  Future<void> openOnDays(int days) async {
    for (var i = 0; i < days; i++) {
      if (i > 0) now = now.add(const Duration(days: 1));
      await prompt().recordOpen();
    }
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    now = DateTime(2027, 1, 2, 10);
  });

  group('StarPrompt', () {
    test('is not due before the fifth day of use', () async {
      await prompt().recordOpen();
      expect(prompt().isDue, isFalse);
      await openOnDays(4);
      expect(prompt().daysUsed, 4);
      expect(prompt().isDue, isFalse);
    });

    test('counts the same day once', () async {
      await prompt().recordOpen();
      now = now.add(const Duration(hours: 10));
      await prompt().recordOpen();
      expect(prompt().daysUsed, 1);
    });

    test('is due on the fifth distinct day', () async {
      await openOnDays(5);
      expect(prompt().daysUsed, 5);
      expect(prompt().isDue, isTrue);
    });

    test('Later asks again once 30 days later, then never again', () async {
      await openOnDays(5);
      await prompt().answer(StarPromptAnswer.later);
      expect(prompt().isDue, isFalse);

      now = now.add(const Duration(days: 29));
      await prompt().recordOpen();
      expect(prompt().isDue, isFalse);

      now = now.add(const Duration(days: 1));
      await prompt().recordOpen();
      expect(prompt().isDue, isTrue);

      await prompt().answer(StarPromptAnswer.later);
      now = now.add(const Duration(days: 60));
      await prompt().recordOpen();
      expect(prompt().isDue, isFalse);
    });

    test('Star stops the prompt for good', () async {
      await openOnDays(5);
      await prompt().answer(StarPromptAnswer.star);
      now = now.add(const Duration(days: 60));
      await prompt().recordOpen();
      expect(prompt().isDue, isFalse);
    });

    test('Star on the reminder stops it too', () async {
      await openOnDays(5);
      await prompt().answer(StarPromptAnswer.later);
      now = now.add(StarPrompt.reminderDelay);
      expect(prompt().isDue, isTrue);
      await prompt().answer(StarPromptAnswer.star);
      now = now.add(const Duration(days: 60));
      expect(prompt().isDue, isFalse);
    });
  });

  group('showStarPromptSheet', () {
    setUp(() => S.load(const Locale('en')));

    Future<StarPromptAnswer> answerWith(WidgetTester tester, Future<void> Function() action) async {
      StarPromptAnswer? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showStarPromptSheet(context),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(S.current.Star_Prompt_Title), findsOneWidget);
      expect(find.text(S.current.Star_Prompt_Body), findsOneWidget);
      await action();
      await tester.pumpAndSettle();
      expect(find.text(S.current.Star_Prompt_Title), findsNothing);
      return result!;
    }

    testWidgets('Star on GitHub returns star', (tester) async {
      final answer = await answerWith(tester, () => tester.tap(find.text(S.current.Star_Prompt_Star)));
      expect(answer, StarPromptAnswer.star);
    });

    testWidgets('Later returns later', (tester) async {
      final answer = await answerWith(tester, () => tester.tap(find.text(S.current.Star_Prompt_Later)));
      expect(answer, StarPromptAnswer.later);
    });

    testWidgets('a tap outside counts as later', (tester) async {
      final answer = await answerWith(tester, () => tester.tapAt(const Offset(20, 20)));
      expect(answer, StarPromptAnswer.later);
    });
  });
}
