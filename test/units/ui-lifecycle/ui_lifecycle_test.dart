import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/utils/deferred_dispose.dart';
import 'package:mywatchlist/widgets/user/list/bulk/list_bulk.dart';

class _CountingNotifier extends ChangeNotifier {
  int disposeCalls = 0;

  @override
  void dispose() {
    disposeCalls++;
    super.dispose();
  }
}

class _DeferredDisposerHost extends StatefulWidget {
  final _CountingNotifier notifier;

  const _DeferredDisposerHost({required this.notifier});

  @override
  State<_DeferredDisposerHost> createState() => _DeferredDisposerHostState();
}

class _DeferredDisposerHostState extends State<_DeferredDisposerHost> {
  final DeferredDisposer _disposer = DeferredDisposer();

  @override
  void initState() {
    super.initState();
    _disposer.schedule(widget.notifier);
  }

  @override
  void dispose() {
    _disposer.disposeAll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

Widget _localizedApp(Widget home) => MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale('en'),
      home: home,
    );

void main() {
  setUp(() async {
    await S.load(const Locale('en'));
  });

  group('DeferredDisposer (F-20)', () {
    testWidgets(
        'disposes notifier exactly once when route unmounts before post-frame callback fires',
        (tester) async {
      final notifier = _CountingNotifier();

      await tester.pumpWidget(_localizedApp(_DeferredDisposerHost(notifier: notifier)));
      // Unmount immediately on next frame before any extra frame callbacks settle.
      await tester.pumpWidget(_localizedApp(const SizedBox.shrink()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(notifier.disposeCalls, 1);
    });

    testWidgets('disposes notifier once after current frame when widget stays mounted',
        (tester) async {
      final disposer = DeferredDisposer();
      final notifier = _CountingNotifier();

      await tester.pumpWidget(_localizedApp(const SizedBox.shrink()));
      disposer.schedule(notifier);
      expect(disposer.pendingCount, 1);
      expect(notifier.disposeCalls, 0);

      await tester.pump();
      expect(disposer.pendingCount, 0);
      expect(notifier.disposeCalls, 1);

      // Subsequent disposeAll is a no-op.
      disposer.disposeAll();
      expect(notifier.disposeCalls, 1);
    });
  });

  group('runBulkWithProgress (F-19a)', () {
    testWidgets(
        'dismisses dialog in finally and disposes progress notifier safely when work throws',
        (tester) async {
      final completer = Completer<BulkResult>();
      Object? caught;

      await tester.pumpWidget(_localizedApp(
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                try {
                  await runBulkWithProgress(
                    context,
                    total: 4,
                    work: (onProgress) {
                      onProgress(1);
                      return completer.future;
                    },
                  );
                } catch (e) {
                  caught = e;
                }
              },
              child: const Text('RunBulk'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('RunBulk'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(AlertDialog), findsOneWidget);

      completer.completeError(StateError('network boom'));
      // Pump mid-exit animation frames to verify ValueNotifier stays alive until route completes.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(caught, isA<StateError>());
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('Constants helpers (F-64a, Round 10 Item 3)', () {
    test('nullOrEmpty handles String, List, Set, Map, and null accurately', () {
      expect(nullOrEmpty(null), isTrue);
      expect(nullOrEmpty(''), isTrue);
      expect(nullOrEmpty('   '), isTrue);
      expect(nullOrEmpty('https://img.youtube.com/vi/abc/hqdefault.jpg'), isFalse);
      expect(nullOrEmpty(<int>[]), isTrue);
      expect(nullOrEmpty(<int>[1]), isFalse);
      expect(nullOrEmpty(<String>{}), isTrue);
      expect(nullOrEmpty(<String>{'a'}), isFalse);
      expect(nullOrEmpty(<String, int>{}), isTrue);
      expect(nullOrEmpty(<String, int>{'a': 1}), isFalse);
    });

    test('StringExtension.alphaDigitExp matches single ASCII letter or digit only', () {
      expect(StringExtension.alphaDigitExp.hasMatch('a'), isTrue);
      expect(StringExtension.alphaDigitExp.hasMatch('Z'), isTrue);
      expect(StringExtension.alphaDigitExp.hasMatch('7'), isTrue);
      expect(StringExtension.alphaDigitExp.hasMatch('ab'), isFalse);
      expect(StringExtension.alphaDigitExp.hasMatch(''), isFalse);
      expect(StringExtension.alphaDigitExp.hasMatch('!'), isFalse);
    });
  });
}
