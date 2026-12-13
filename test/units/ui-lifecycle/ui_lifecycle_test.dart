import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/utils/deferred_dispose.dart';
import 'package:mywatchlist/widgets/forum/bbcode_widget.dart';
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

  group('BbcodeWidget hardening & Round 10 Item 6 (F-52)', () {
    const widget = BbcodeWidget(body: '');

    test('safeDecodeComponent handles malformed percent-encoding without throwing', () {
      expect(BbcodeWidget.safeDecodeComponent('hello%20world'), 'hello world');
      expect(BbcodeWidget.safeDecodeComponent('100%'), '100%');
      expect(BbcodeWidget.safeDecodeComponent('%E0%A4%A'), '%E0%A4%A');
    });

    test('parseMalUrl anchors host strictly to myanimelist.net', () {
      final anime = BbcodeWidget.parseMalUrl('https://myanimelist.net/anime/5114/FMAB');
      expect(anime?.kind, 'anime');
      expect(anime?.value, '5114');

      final profile = BbcodeWidget.parseMalUrl('https://myanimelist.net/profile/User%20Name');
      expect(profile?.kind, 'profile');
      expect(profile?.value, 'User Name');

      expect(
        BbcodeWidget.parseMalUrl('https://evil.example/myanimelist.net/anime/5114'),
        isNull,
      );
      expect(
        BbcodeWidget.parseMalUrl('javascript:myanimelist.net/anime/5114'),
        isNull,
      );
    });

    test('applyTransform preserves newlines, sizes up to 200%, alignments, quotes, linked images, and [yt]', () {
      final html = widget.applyTransform(
        'Line 1\nLine 2\n'
        '[size=200]Big Title[/size]\n'
        '[img align=left]https://cdn.example/a.jpg[/img]\n'
        '[left]Left text[/left][justify]Justified[/justify][sub]2[/sub][sup]3[/sup]\n'
        '[quote]Plain framed box[/quote]\n'
        '[url=https://myanimelist.net/anime/1][img]https://cdn.example/b.jpg[/img][/url]\n'
        '[yt]dQw4w9WgXcQ[/yt]',
      );

      expect(html, contains('Line 1<br />Line 2'));
      expect(html, contains('font-size: 200%'));
      expect(html, contains('align="left"'));
      expect(html, contains('text-align: left'));
      expect(html, contains('text-align: justify'));
      expect(html, contains('<sub>2</sub>'));
      expect(html, contains('<sup>3</sup>'));
      expect(html, contains('<blockquote>Plain framed box</blockquote>'));
      expect(
        html,
        contains('<a href="https://myanimelist.net/anime/1"><img src="https://cdn.example/b.jpg"'),
      );
      expect(html, contains('youtube.com/embed/dQw4w9WgXcQ'));
    });
  });

  group('ui-lifecycle l10n strings (F-50, Round 10 Item 8)', () {
    test('English and French swipe hints and web clear-dates strings load cleanly', () async {
      await S.load(const Locale('en'));
      expect(S.current.Edit_Swipe_Hint_Expand, 'Swipe up for more options');
      expect(S.current.Edit_Swipe_Hint_Collapse, 'Swipe down to collapse');
      expect(S.current.Edit_Clear_Dates_Web_Desc, isNotEmpty);

      await S.load(const Locale('fr', 'FR'));
      expect(S.current.Edit_Swipe_Hint_Expand, contains('Glissez'));
      expect(S.current.Edit_Swipe_Hint_Collapse, contains('Glissez'));
      expect(S.current.Edit_Clear_Dates_Web_Desc, contains('MyAnimeList'));
      await S.load(const Locale('en'));
    });
  });
}
