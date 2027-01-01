import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_app_settings_page.dart';
import 'package:mywatchlist/pages/settings/settings_section.dart';

/// The Kitsu account is its own app, on MyAnimeList's shell: Home, Search, My List, Explore and
/// Profile, opening on the saved start page (Home by default).
void main() {
  test('the home shell hands a Kitsu account to the Kitsu app, every page kept', () {
    final source = File('lib/screens/home_screen.dart').readAsStringSync();
    expect(source, contains('if (tracker == AccountType.kitsu) return const KitsuApp();'));
    final app = File('lib/apps/kitsu/kitsu_app.dart').readAsStringSync();
    for (final page in [
      'KitsuSearchPage()',
      'KitsuExplorePage(embedded: true)',
      'KitsuHomePage(embedded: true)',
      'KitsuUserPage(embedded: true)',
      'KitsuUserProfilePage(',
    ]) {
      expect(app, contains(page), reason: page);
    }
    expect(app, contains('late int _index = KitsuStartTab.instance.value.index;'), reason: 'opens on the start page');
  });

  test('the Kitsu settings have no MyAnimeList-only page', () {
    const malOnly = {
      // The home layout is per tracker since #348: not MyAnimeList-only any more.
      SettingsSection.animeManga,
      SettingsSection.dub,
      SettingsSection.dataSources,
      SettingsSection.userPreferences,
    };
    expect(KitsuAppSettingsPage.appSections.where(malOnly.contains), isEmpty);
  });
}
