import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/updater/update_controller.dart' show formatBytes;

void main() {
  group('l10n-quality: French & Arabic coverage and wording', () {
    test('every unit fragment in lib/l10n/units/*/ has 100% French key coverage', () {
      final unitsDir = Directory('lib/l10n/units');
      expect(unitsDir.existsSync(), isTrue);
      final missing = <String>[];
      for (final entity in unitsDir.listSync().whereType<Directory>()) {
        final enFile = File('${entity.path}/intl_en.arb');
        if (!enFile.existsSync()) continue;
        final unitName = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
        final frFile = File('${entity.path}/intl_fr_FR.arb');
        final en = jsonDecode(enFile.readAsStringSync()) as Map<String, dynamic>;
        final fr = frFile.existsSync()
            ? jsonDecode(frFile.readAsStringSync()) as Map<String, dynamic>
            : <String, dynamic>{};
        for (final key in en.keys.where((k) => !k.startsWith('@'))) {
          if (!fr.containsKey(key)) {
            missing.add('$unitName:$key');
          }
        }
      }
      expect(missing, isEmpty, reason: 'Missing French translations: $missing');
    });

    test('l10n-pipeline has Arabic translations for all language picker strings', () async {
      final en = jsonDecode(File('lib/l10n/units/l10n-pipeline/intl_en.arb').readAsStringSync())
          as Map<String, dynamic>;
      final ar = jsonDecode(File('lib/l10n/units/l10n-pipeline/intl_ar_EG.arb').readAsStringSync())
          as Map<String, dynamic>;
      for (final key in en.keys.where((k) => !k.startsWith('@'))) {
        expect(ar[key], isA<String>(), reason: 'Missing Arabic key $key');
        expect((ar[key] as String).trim(), isNotEmpty);
        expect(ar[key], isNot(equals(en[key])), reason: 'Arabic key $key left in English');
      }
      await S.load(const Locale('ar', 'EG'));
      expect(S.current.Language_Use_System, isNot('Use system language'));
      expect(S.current.Language_Available, isNot('Available languages'));
      expect(S.current.Language_Changed_To('العربية'), contains('العربية'));
      await S.load(const Locale('en'));
    });

    test('base French translations fix DailyAL machine-translation defects', () async {
      await S.load(const Locale('fr', 'FR'));
      expect(S.current.About, 'À propos');
      expect(S.current.Close, 'Fermer');
      expect(S.current.Pictures, 'Images');
      expect(S.current.Dub_Settings, 'Doublage');
      expect(S.current.Streaming_Platforms, 'Plateformes de streaming');
      expect(S.current.Top_ONA, 'Top ONA');
      expect(S.current.Top_OVA, 'Top OVA');
      expect(S.current.Top_TV_Shows, 'Top séries TV');
      expect(S.current.Top_Airing_Anime, 'Top animes en cours');
      expect(S.current.All_time_Favorites, 'Favoris de tous les temps');
      expect(S.current.Spanish, 'Espagnol');
      expect(S.current.German, 'Allemand');
      expect(S.current.Indonesian, 'Indonésien');
      expect(S.current.Turkish, 'Turc');
      expect(S.current.Action, 'Action');
      expect(S.current.Award_Winning, 'Primé');
      expect(S.current.Slice_of_Life, 'Tranche de vie');
      expect(S.current.Supernatural, 'Surnaturel');
      expect(S.current.Dropped, 'Abandonné');
      expect(S.current.Completed, 'Terminé');
      expect(S.current.Watching, 'En cours');
      expect(S.current.Backup_And_Restore_desc, isNot(contains('cloud')));
      expect(S.current.About_desc, isNot(contains('taux')));
      expect(S.current.Language_Use_System, 'Utiliser la langue du système');
      expect(S.current.Language_Available, 'Langues disponibles');
      await S.load(const Locale('en'));
    });

    test('update_controller.dart exports locale-aware formatBytes', () async {
      final bytes = (115.4 * 1024 * 1024).round();
      await S.load(const Locale('en'));
      expect(formatBytes(512), '512 B');
      expect(formatBytes(bytes), '115.4 MB');
      await S.load(const Locale('fr', 'FR'));
      expect(formatBytes(512), '512 o');
      expect(formatBytes(bytes), '115,4 Mo');
      await S.load(const Locale('en'));
    });
  });
}
