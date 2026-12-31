import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/settings/settings_section.dart';
import 'package:mywatchlist/screens/settings/settings_search_index.dart';
import 'package:mywatchlist/screens/settings/settings_search_screen.dart';

void main() {
  setUpAll(() async => S.load(const Locale('en')));

  test('finds a page by its name and an option by its title or description', () {
    final pages = searchSettings('downloads');
    expect(pages.first.section, SettingsSection.downloads);
    expect(pages.first.option, isNull);

    final quote = searchSettings('last quote');
    expect(quote.map((h) => h.section), contains(SettingsSection.userPreferences));
    expect(quote.firstWhere((h) => h.section == SettingsSection.userPreferences).option, S.current.Prefs_Last_Quote);

    expect(searchSettings('   '), isEmpty);
    expect(searchSettings('zzzz nothing'), isEmpty);
  });

  test('every word must match, accents and case ignored', () {
    final index = [SettingsSearchEntry(SettingsSection.theme, () => 'Thème sombre', () => 'Couleurs')];
    expect(searchSettings('THEME couleurs', index: index).where((h) => h.option != null), hasLength(1));
    expect(searchSettings('theme police', index: index).where((h) => h.option != null), isEmpty);
  });

  test('the index only points to strings that exist', () {
    for (final entry in settingsSearchIndex) {
      expect(entry.title(), isNotEmpty);
    }
  });
}
