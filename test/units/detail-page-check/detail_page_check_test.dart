import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mwl_api/client/http_connect.dart';
import 'package:mwl_api/handlers/handler_core.dart' show detailPageOrNull;
import 'package:mwl_commons/mwl_commons.dart' show ContentType, HtmlParsers;

Map<String, dynamic>? _read(String body, ContentType type) => detailPageOrNull(
    HttpConnect.parseHtml(body, (doc) => HtmlParsers.parseAnimeDetailedHtml(doc, type: type))
        as Map<String, dynamic>?);

void main() {
  test('a title page is kept', () {
    // The title markup of MAL's pages (2026-12).
    const anime = '<div class="h1-title"><h1 class="title-name h1_bold_none">'
        '<strong>Shelter (Music)</strong></h1></div>';
    const manga = '<span class="h1 edit-info"><span itemprop="name">Berserk</span></span>';
    expect(_read(anime, ContentType.anime)?['title'], 'Shelter (Music)');
    expect(_read(manga, ContentType.manga)?['title'], 'Berserk');
    for (final env in ['MWL_REAL_ANIME', 'MWL_REAL_MANGA']) {
      final path = Platform.environment[env];
      if (path == null) continue;
      final type = env.endsWith('MANGA') ? ContentType.manga : ContentType.anime;
      expect(_read(File(path).readAsStringSync(), type)?['title'], isNotEmpty, reason: path);
    }
  });

  test('another page answered with 200 is a failure, so it is never cached', () {
    const maintenance = '<html><body><h1>MyAnimeList is under maintenance</h1></body></html>';
    expect(_read(maintenance, ContentType.anime), isNull);
    expect(_read(maintenance, ContentType.manga), isNull);
    expect(detailPageOrNull(null), isNull);
  });
}
