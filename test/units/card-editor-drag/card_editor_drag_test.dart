import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/user/list/card_layout_editor.dart';
import 'package:mywatchlist/widgets/user/list/cards/custom_entry_card.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _entry = ListEntryView(
    id: 1,
    category: 'anime',
    title: 'Frieren',
    mediaType: 'tv',
    genres: ['Adventure', 'Drama'],
    total: 28,
    progress: 4);

/// Opens the editor on [props] and returns a getter for what Save pops.
Future<ContentCardProps? Function()> _open(WidgetTester tester, ContentCardProps props) async {
  ContentCardProps? saved;
  // Tall enough to show the whole editor without scrolling.
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.delegate.supportedLocales,
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () async => saved = await Navigator.of(context).push<ContentCardProps>(
              MaterialPageRoute(builder: (_) => CardLayoutEditor(props: props, sample: _entry))),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => saved;
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.text(S.current.UserList_Save));
  await tester.pumpAndSettle();
}

Finder _inCard(Finder f) => find.descendant(of: find.byType(CustomEntryCard), matching: f);

CustomizableField _field(ContentCardProps p, CustomizableFieldType t) =>
    p.fields.firstWhere((f) => f.type == t);

ContentCardProps _layout() => builtInCardLayout(BuiltInCardStyle.comfortable).copyWith(id: 'x');

void main() {
  setUpAll(() => S.load(const Locale('en')));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a hidden field is drawn only while it is selected', (tester) async {
    final layout = _layout();
    expect(_field(layout, CustomizableFieldType.genre).hidden, isTrue);
    await _open(tester, layout);
    final genres = _inCard(find.textContaining('Adventure'));
    expect(genres, findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, CustomizableFieldType.genre.label));
    await tester.pumpAndSettle();
    expect(genres, findsOneWidget);
  });

  testWidgets('the selected field moves down when dragged down, without scrolling the page',
      (tester) async {
    final layout = _layout();
    final saved = await _open(tester, layout);
    final title = _inCard(find.text('Frieren'));
    await tester.tap(title);
    await tester.pumpAndSettle();

    await tester.drag(title, const Offset(0, 30));
    await tester.pumpAndSettle();
    // Still selected: its move arrows stay on screen.
    expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
    await _save(tester);
    final before = _field(layout, CustomizableFieldType.title).position;
    final after = _field(saved()!, CustomizableFieldType.title).position;
    expect(after.top, greaterThan(before.top!));
  });

  testWidgets('a field cannot leave the card', (tester) async {
    final saved = await _open(tester, _layout());
    final title = _inCard(find.text('Frieren'));
    await tester.tap(title);
    await tester.pumpAndSettle();

    await tester.drag(title, const Offset(2000, 2000));
    await tester.pumpAndSettle();
    await _save(tester);
    final p = _field(saved()!, CustomizableFieldType.title).position;
    final start = _field(_layout(), CustomizableFieldType.title).position;
    // Anchored on both sides, the title stops at the border with its width unchanged.
    if (start.left != null && start.right != null) {
      expect(p.right, 0);
      expect(p.left! + p.right!, start.left! + start.right!);
    }
    final cardWidth = tester.view.physicalSize.width / tester.view.devicePixelRatio - 20;
    expect(p.left, lessThanOrEqualTo(cardWidth - 24));
    expect(p.top, lessThanOrEqualTo(saved()!.height - 12));
  });

  testWidgets('holding an arrow keeps moving the field', (tester) async {
    final layout = _layout();
    final saved = await _open(tester, layout);
    await tester.tap(_inCard(find.text('Frieren')));
    await tester.pumpAndSettle();

    final down = find.byIcon(Icons.arrow_downward_rounded);
    final gesture = await tester.startGesture(tester.getCenter(down));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
    await _save(tester);
    final before = _field(layout, CustomizableFieldType.title).position.top!;
    // One tap moves 4 px; holding moves it several times.
    expect(_field(saved()!, CustomizableFieldType.title).position.top, greaterThan(before + 8));
  });
}
