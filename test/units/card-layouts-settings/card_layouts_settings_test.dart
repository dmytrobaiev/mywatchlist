import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/prefs/card_profiles_section.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/user/list/card_layout_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<PreferencesBloc> _bloc({List<ContentCardProps> profiles = const []}) async {
  SharedPreferences.setMockInitialValues({});
  final bloc = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
  if (profiles.isNotEmpty) {
    bloc.add(ListPreferencesChanged((p) => p.copyWith(cardProfiles: profiles)));
  }
  return bloc;
}

Widget _app(PreferencesBloc bloc) => BlocProvider.value(
      value: bloc,
      child: MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: const Scaffold(body: SingleChildScrollView(child: CardProfilesSection())),
      ),
    );

void main() {
  setUpAll(() => S.load(const Locale('en')));

  testWidgets('tapping a saved layout opens it in the card editor, and saving keeps it',
      (tester) async {
    final layout = builtInCardLayout(BuiltInCardStyle.compact).copyWith(id: 'a', profileName: 'Mine');
    final bloc = await _bloc(profiles: [layout]);
    await tester.pumpWidget(_app(bloc));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mine'));
    await tester.pumpAndSettle();
    expect(find.byType(CardLayoutEditor), findsOneWidget);

    await tester.tap(find.text(S.current.UserList_Save));
    await tester.pumpAndSettle();
    expect(find.byType(CardLayoutEditor), findsNothing);
    expect(bloc.state.list.cardProfiles.map((p) => p.id), ['a']);
  });

  testWidgets('New layout starts from a style and opens the editor; saving adds it',
      (tester) async {
    final bloc = await _bloc();
    await tester.pumpWidget(_app(bloc));
    await tester.pumpAndSettle();

    await tester.tap(find.text(S.current.Prefs_Cards_New));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('card-start-spacious')));
    await tester.pumpAndSettle();
    expect(find.byType(CardLayoutEditor), findsOneWidget);
    expect(bloc.state.list.cardProfiles, isEmpty);

    await tester.tap(find.text(S.current.UserList_Save));
    await tester.pumpAndSettle();
    expect(bloc.state.list.cardProfiles, hasLength(1));
    expect(bloc.state.list.cardProfiles.single.height, 168);
  });
}
