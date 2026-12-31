import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/shell/home_screen.dart';
import 'package:mywatchlist/ui/core/shell/unified_app_shell.dart';
import 'package:mywatchlist/ui/features/settings/views/settings_page.dart';

/// Simkl runs inside the true Catalogue.moe single-app UnifiedAppShell
/// (zero per-tracker UI separation: same Home, Search, Library, Explore,
/// Profile, and Settings screens as every other Main List, with Simkl TV Shows
/// & Movies surfaced cleanly as extra categories).
void main() {
  setUpAll(() async {
    await S.load(const Locale('en'));
  });

  test('the home shell delegates to UnifiedAppShell with single canonical screens for Simkl', () {
    final source = File('lib/ui/core/shell/home_screen.dart').readAsStringSync();
    expect(source, contains('return UnifiedAppShell('));
    for (var i = 0; i < HomeTab.count; i++) {
      expect(
        UnifiedAppShell.buildTab(AccountType.simkl, i).runtimeType,
        UnifiedAppShell.buildTab(AccountType.myanimelist, i).runtimeType,
        reason: 'tab $i uses the exact same canonical screen across trackers',
      );
    }
  });

  test('unified SettingsPage is identical across MAL and Simkl', () {
    expect(
      SettingsPage.sectionsFor(AccountType.simkl),
      SettingsPage.sectionsFor(AccountType.myanimelist),
    );
  });

  testWidgets('TrackerSwitchScreen still builds cleanly for legacy callers', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: TrackerSwitchScreen(tracker: AccountType.simkl)));
    expect(find.text('Opening Simkl'), findsOneWidget);
  });
}
