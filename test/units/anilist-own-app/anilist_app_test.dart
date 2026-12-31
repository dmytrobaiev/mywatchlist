import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/ui/core/shell/home_screen.dart' show HomeTab;
import 'package:mywatchlist/ui/core/shell/unified_app_shell.dart';
import 'package:mywatchlist/ui/features/settings/views/settings_page.dart';

/// AniList runs inside the true Catalogue.moe single-app UnifiedAppShell
/// (zero per-tracker UI separation: same Home, Search, Library, Explore,
/// Profile, and Settings screens as every other Main List).
void main() {
  test('the home shell delegates to UnifiedAppShell with single canonical screens for AniList', () {
    final source = File('lib/ui/core/shell/home_screen.dart').readAsStringSync();
    expect(source, contains('return UnifiedAppShell('));
    for (var i = 0; i < HomeTab.count; i++) {
      expect(
        UnifiedAppShell.buildTab(AccountType.anilist, i).runtimeType,
        UnifiedAppShell.buildTab(AccountType.myanimelist, i).runtimeType,
        reason: 'tab $i uses the exact same canonical screen across trackers',
      );
    }
  });

  test('unified SettingsPage is identical across MAL and AniList', () {
    expect(
      SettingsPage.sectionsFor(AccountType.anilist),
      SettingsPage.sectionsFor(AccountType.myanimelist),
    );
  });
}
