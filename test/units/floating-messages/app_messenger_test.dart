import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_messenger.dart';

Widget _app({required void Function(BuildContext) onShow, VoidCallback? onPage}) => MaterialApp(
      builder: (context, child) => AppMessenger(child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          body: Stack(children: [
            Positioned.fill(child: GestureDetector(onTap: onPage, behavior: HitTestBehavior.opaque)),
            Center(child: TextButton(onPressed: () => onShow(context), child: const Text('show'))),
          ]),
        ),
      ),
    );

void main() {
  testWidgets('a plain snackbar shows as the pill and its x closes it', (tester) async {
    await tester.pumpWidget(_app(
      onShow: (c) => ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Title copied'))),
    ));
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
    expect(find.byType(MessagePill), findsOneWidget);
    expect(find.text('Title copied'), findsOneWidget);
    final pill = tester.getSize(find.descendant(of: find.byType(MessagePill), matching: find.byType(Material)).first);
    expect(pill.width, lessThan(400), reason: 'as wide as its text, not the whole screen');

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Title copied'), findsNothing);
  });

  testWidgets('the action runs and closes the pill', (tester) async {
    var undone = 0;
    await tester.pumpWidget(_app(
      onShow: (c) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(
        content: const Text('Removed'),
        action: SnackBarAction(label: 'Undo', onPressed: () => undone++),
      )),
    ));
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Removed'), findsNothing);
  });

  testWidgets('taps beside the pill reach the page', (tester) async {
    var pageTaps = 0;
    await tester.pumpWidget(_app(
      onShow: (c) => ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Hi'))),
      onPage: () => pageTaps++,
    ));
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
    final pill = tester.getRect(find.byType(MessagePill));
    await tester.tapAt(Offset(20, pill.center.dy));
    expect(pageTaps, 1);
    expect(find.text('Hi'), findsOneWidget);
  });
}
