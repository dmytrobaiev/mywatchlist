import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/cards/entry_cards.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/cards/entry_parts.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget child, {double textScale = 1}) => MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(body: child),
    );

final _actions = EntryActions(
  onOpen: (_) {},
  onEdit: (_) {},
  onStep: null,
  canStep: (_) => false,
  busy: ValueNotifier(const <int>{}),
);

const _entry = ListEntryView(
  id: 1,
  malId: 1,
  category: 'anime',
  title: 'The Angel Next Door Spoils Me Rotten 2',
  mediaType: 'tv',
  total: 12,
  progress: 1,
  status: ListEntryStatus.current,
  releaseState: ReleaseState.finished,
  genres: ['Romance', 'School'],
);

void main() {
  setUpAll(() => S.load(const Locale('en')));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('card size preference', () {
    test('defaults to the built-in size and survives a save', () {
      const d = ListPreferences();
      expect(d.cardScale, 1.0);
      final saved = ListPreferences.fromJson(d.copyWith(cardScale: 1.3).toJson());
      expect(saved.cardScale, 1.3);
      // An old save without the field keeps the built-in size.
      expect(ListPreferences.fromJson(const {}).cardScale, 1.0);
    });

    test('row heights grow with the size, unchanged at the normal size', () {
      expect(listRowExtent(DisplaySubType.spacious, scale: 1), 176);
      expect(listRowExtent(DisplaySubType.comfortable, scale: 1), 128);
      expect(listRowExtent(DisplaySubType.compact, scale: 1), 88);
      expect(listRowExtent(DisplaySubType.spacious, scale: 1.5), 264);
      expect(listRowExtent(DisplaySubType.compact, scale: 1.5), 132);
    });
  });

  for (final subType in [DisplaySubType.compact, DisplaySubType.comfortable, DisplaySubType.spacious]) {
    for (final scale in ListPreferences.cardScales) {
      // The normal size is the built-in one (normal text); the larger sizes are there for
      // large text, so they are checked with it.
      final textScale = scale == 1.0 ? 1.0 : 1.3;
      testWidgets('${subType.name} row at size $scale (text x$textScale) fits its slot',
          (tester) async {
        tester.view.physicalSize = const Size(720, 1480);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app(
          SizedBox(
            height: listRowExtent(subType, scale: scale),
            child: EntryListTile(
              entry: _entry,
              subType: subType,
              actions: _actions,
              style: EntryCardStyle(scale: scale),
              now: DateTime(2026, 12, 8),
              locale: 'en',
            ),
          ),
          textScale: textScale,
        ));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
