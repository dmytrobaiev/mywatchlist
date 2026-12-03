import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_review.dart';
import 'package:mywatchlist/services/list_export/mal_xml.dart';
import 'package:mywatchlist/services/list_export/mal_xml_import.dart';
import 'package:mywatchlist/services/updater/release_service.dart';
import 'package:mywatchlist/services/updater/sha1.dart';
import 'package:mywatchlist/services/updater/update_controller.dart';
import 'package:mywatchlist/services/updater/update_dialog.dart';
import 'package:mywatchlist/utils/gallery_saver.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/MAL/review/review_detail_page.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';

import '../../helpers/pump_app.dart';

class _FakeReleases implements ReleaseService {
  final ReleaseInfo? release;

  _FakeReleases(this.release);

  @override
  Future<ReleaseInfo?> latest() async => release;

  @override
  Future<ReleaseInfo?> forVersion(String version) async => release;
}

class _CountingDownloader implements UpdateDownloader {
  final List<int> bytes;
  final String checksumText;
  int fetchCount = 0;
  int downloadCount = 0;

  _CountingDownloader(this.bytes, this.checksumText);

  @override
  Future<String> fetchText(Uri url) async {
    fetchCount++;
    return checksumText;
  }

  @override
  Future<void> download(
    Uri url,
    File dest,
    CancelToken token,
    void Function(int, int?) onProgress,
  ) async {
    downloadCount++;
    await dest.writeAsBytes(bytes);
    onProgress(bytes.length, bytes.length);
  }
}

class _FakeInstaller implements ApkInstaller {
  final List<String> installed = [];

  @override
  Future<InstallResult> install(String path) async {
    installed.add(path);
    return InstallResult.started;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => S.load(const Locale('en')));

  group('WebLauncher scheme restriction with confirm: false (F-49)', () {
    final opened = <Uri>[];

    setUp(() {
      opened.clear();
      WebLauncher.opener = (uri, {barColor, onBarColor, external = true}) async {
        opened.add(uri);
        return true;
      };
      WebLauncher.internalLinkHandler = null;
    });

    tearDown(() {
      WebLauncher.opener = defaultUrlOpener;
      WebLauncher.internalLinkHandler = null;
    });

    Future<void> pumpOpenLink(WidgetTester tester, String url, {required bool confirm}) =>
        pumpInApp(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => openLink(context, url, confirm: confirm),
              child: const Text('go'),
            ),
          ),
        );

    for (final url in [
      'tel:+15551234567',
      'javascript:alert(1)',
      'intent://evil#Intent;end',
      'file:///etc/passwd',
      'mailto:user@example.com',
    ]) {
      testWidgets('never bypasses confirmation for non-http scheme: $url', (tester) async {
        await pumpOpenLink(tester, url, confirm: false);
        await tester.tap(find.text('go'));
        await tester.pumpAndSettle();

        expect(opened, isEmpty);
        expect(find.byType(AlertDialog), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(opened, isEmpty);
      });
    }

    testWidgets('still allows https and http links to bypass confirmation when confirm: false',
        (tester) async {
      await pumpOpenLink(tester, 'https://example.com/ok', confirm: false);
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(opened, [Uri.parse('https://example.com/ok')]);
    });
  });

  group('Explicit Open in Browser buttons bypass internal router (F-48)', () {
    final opened = <Uri>[];
    var internalCalled = false;

    setUp(() {
      opened.clear();
      internalCalled = false;
      WebLauncher.internalLinkHandler = (context, link) async {
        internalCalled = true;
        return true;
      };
      WebLauncher.opener = (uri, {barColor, onBarColor, external = true}) async {
        opened.add(uri);
        return true;
      };
    });

    tearDown(() {
      WebLauncher.internalLinkHandler = null;
      WebLauncher.opener = defaultUrlOpener;
    });

    testWidgets('ReviewDetailPage browser button calls openInBrowser directly', (tester) async {
      final review = AnimeReview(
        malId: 123,
        url: 'https://myanimelist.net/reviews.php?id=123',
        review: 'Great show',
        score: 9,
      );
      await pumpInApp(tester, Scaffold(body: ReviewDetailPage(review: review)));
      await tester.tap(find.byIcon(Icons.open_in_browser));
      await tester.pumpAndSettle();

      expect(internalCalled, isFalse);
      expect(opened, [Uri.parse('https://myanimelist.net/reviews.php?id=123')]);
    });
  });

  group('image_preview MediaStore & URL guards (F-17, F-49, F-53b)', () {
    const toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    late List<MethodCall> galleryCalls;

    setUp(() {
      galleryCalls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(GallerySaver.channel, (call) async {
        galleryCalls.add(call);
        if (call.method == 'saveImage') return true;
        return null;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(toastChannel, (call) async => true);
      GallerySaver.isAndroid = () => true;
      GallerySaver.androidSdkInt = () async => 33;
    });

    tearDown(() {
      GallerySaver.isAndroid = () => !Platform.isLinux && Platform.isAndroid;
      GallerySaver.androidSdkInt = () async => null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(GallerySaver.channel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(toastChannel, null);
      WebLauncher.opener = defaultUrlOpener;
      WebLauncher.internalLinkHandler = null;
    });

    test('saveImageBytes routes through GallerySaver.saveImageBytes', () async {
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      await saveImageBytes(bytes);

      expect(galleryCalls, hasLength(1));
      expect(galleryCalls.single.method, 'saveImage');
      final args = Map<String, Object?>.from(galleryCalls.single.arguments as Map);
      expect(args['bytes'], bytes);
      expect(args['mimeType'], 'image/jpeg');
    });

    testWidgets('imageButtons routes Open in Browser through openInBrowser and guards local assets',
        (tester) async {
      final opened = <Uri>[];
      WebLauncher.opener = (uri, {barColor, onBarColor, external = true}) async {
        opened.add(uri);
        return true;
      };

      await pumpInApp(
        tester,
        Builder(
          builder: (context) => imageButtons('https://cdn.myanimelist.net/images/a.jpg', context),
        ),
      );
      await tester.tap(find.byIcon(Icons.open_in_new));
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse('https://cdn.myanimelist.net/images/a.jpg')]);

      opened.clear();
      await pumpInApp(
        tester,
        Builder(
          builder: (context) => imageButtons('assets/images/logo.png', context),
        ),
      );
      expect(find.byIcon(Icons.open_in_new), findsNothing);
    });
  });

  group('UpdateController double-tap serialization & GitHub host allowlist (F-54)', () {
    late Directory tmp;

    setUp(() => tmp = Directory.systemTemp.createTempSync('mwl_upd_u7_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('double-tap before abis() resolves serializes into a single download', () async {
      final bytes = utf8.encode('apk-bytes');
      final sum = await sha1OfStream(Stream.value(bytes));
      final abisCompleter = Completer<List<String>>();
      var abisCalls = 0;
      final downloader = _CountingDownloader(bytes, '$sum  app.apk');
      final installer = _FakeInstaller();

      final release = ReleaseInfo(
        tag: '2026.12.1',
        url: 'https://github.com/goddivor/mywatchlist/releases/tag/2026.12.1',
        assets: const [
          ReleaseAsset(
            name: 'MyWatchList-v2026.12.1-arm64-v8a.apk',
            url: 'https://github.com/goddivor/mywatchlist/releases/download/2026.12.1/app-arm64-v8a.apk',
            size: 9,
          ),
          ReleaseAsset(
            name: 'MyWatchList-v2026.12.1-arm64-v8a.apk.sha1',
            url: 'https://github.com/goddivor/mywatchlist/releases/download/2026.12.1/app-arm64-v8a.apk.sha1',
          ),
        ],
      );

      final controller = UpdateController(
        currentVersion: '2026.11.1',
        releases: _FakeReleases(release),
        env: UpdateEnvironment(
          downloader: downloader,
          installer: installer,
          abis: () {
            abisCalls++;
            return abisCalls == 1 ? Future.value(const ['arm64-v8a']) : abisCompleter.future;
          },
          downloadDir: () async => Directory('${tmp.path}/updates'),
          supported: true,
        ),
      );

      await controller.check();
      expect(controller.phase, UpdatePhase.available);

      final first = controller.downloadAndInstall();
      // Phase must transition synchronously before awaiting _safeAbis().
      expect(controller.phase, UpdatePhase.downloading);

      final second = controller.downloadAndInstall();
      abisCompleter.complete(const ['arm64-v8a']);
      await Future.wait([first, second]);

      expect(abisCalls, 2); // 1 during check(), 1 during first downloadAndInstall()
      expect(downloader.fetchCount, 1);
      expect(downloader.downloadCount, 1);
      expect(installer.installed, hasLength(1));
      controller.dispose();
    });

    test('HttpUpdateDownloader rejects non-GitHub hosts and non-https URLs', () async {
      var networkCalls = 0;
      final client = MockClient((request) async {
        networkCalls++;
        return http.Response('ok', 200);
      });
      final downloader = HttpUpdateDownloader(client: client);
      final installer = _FakeInstaller();

      final evilRelease = ReleaseInfo(
        tag: '2026.12.1',
        url: 'https://evil.example/release',
        assets: const [
          ReleaseAsset(
            name: 'MyWatchList-v2026.12.1-universal.apk',
            url: 'https://evil.example/MyWatchList.apk',
            size: 10,
          ),
          ReleaseAsset(
            name: 'MyWatchList-v2026.12.1-universal.apk.sha1',
            url: 'https://evil.example/MyWatchList.apk.sha1',
          ),
        ],
      );

      final controller = UpdateController(
        currentVersion: '2026.11.1',
        releases: _FakeReleases(evilRelease),
        env: UpdateEnvironment(
          downloader: downloader,
          installer: installer,
          abis: () async => const ['arm64-v8a'],
          downloadDir: () async => Directory('${tmp.path}/updates'),
          supported: true,
        ),
      );

      await controller.check();
      await controller.downloadAndInstall();

      expect(controller.phase, UpdatePhase.failed);
      expect(controller.failure, UpdateFailure.download);
      expect(networkCalls, 0);
      expect(installer.installed, isEmpty);
      controller.dispose();
      client.close();
    });

    test('HttpUpdateDownloader allows GitHub redirect to objects.githubusercontent.com and blocks evil redirect',
        () async {
      final bytes = utf8.encode('good-apk');
      final sum = await sha1OfStream(Stream.value(bytes));
      final visited = <Uri>[];
      final client = MockClient((request) async {
        visited.add(request.url);
        if (request.url.host == 'github.com' && request.url.path.endsWith('.sha1')) {
          return http.Response(
            '',
            302,
            headers: {'location': 'https://objects.githubusercontent.com/sha1.txt'},
          );
        }
        if (request.url.host == 'objects.githubusercontent.com') {
          return http.Response('$sum  app.apk', 200);
        }
        if (request.url.host == 'github.com' && request.url.path.endsWith('good.apk')) {
          return http.Response(
            '',
            302,
            headers: {'location': 'https://release-assets.githubusercontent.com/good.apk'},
          );
        }
        if (request.url.host == 'release-assets.githubusercontent.com') {
          return http.Response.bytes(bytes, 200);
        }
        if (request.url.host == 'github.com' && request.url.path.endsWith('bad-redirect.apk')) {
          return http.Response(
            '',
            302,
            headers: {'location': 'https://attacker.example/malware.apk'},
          );
        }
        return http.Response('unexpected', 500);
      });

      final downloader = HttpUpdateDownloader(client: client);
      final dest = File('${tmp.path}/good.apk');
      final sha = await downloader.fetchText(
        Uri.parse('https://github.com/goddivor/mywatchlist/releases/download/v1/good.apk.sha1'),
      );
      expect(parseSha1File(sha), sum);

      await downloader.download(
        Uri.parse('https://github.com/goddivor/mywatchlist/releases/download/v1/good.apk'),
        dest,
        CancelToken(),
        (_, __) {},
      );
      expect(dest.readAsBytesSync(), bytes);

      await expectLater(
        downloader.download(
          Uri.parse('https://github.com/goddivor/mywatchlist/releases/download/v1/bad-redirect.apk'),
          File('${tmp.path}/bad.apk'),
          CancelToken(),
          (_, __) {},
        ),
        throwsA(isA<HttpException>()),
      );
      expect(visited.any((u) => u.host == 'attacker.example'), isFalse);
      client.close();
    });

    testWidgets('UpdateDialog falls back to repo releases URL when release.url is not on GitHub',
        (tester) async {
      String? openedUrl;
      final release = ReleaseInfo(
        tag: '2026.12.1',
        url: 'https://evil.example/phish',
        assets: const [],
      );
      await pumpInApp(
        tester,
        UpdateDialog(
          current: '2026.11.1',
          releases: _FakeReleases(release),
          environment: UpdateEnvironment(
            downloader: _CountingDownloader(const [], ''),
            installer: _FakeInstaller(),
            abis: () async => const ['arm64-v8a'],
            downloadDir: () async => Directory('${tmp.path}/updates'),
            supported: false,
          ),
          onOpen: (url) => openedUrl = url,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('View release'));
      await tester.pumpAndSettle();

      expect(openedUrl, '$updaterRepoUrl/releases');
    });
  });

  group('MalXmlReader CDATA safety & gzip bomb cap (F-54)', () {
    test('preserves <!-- --> and </anime> inside CDATA without truncating entries', () {
      const xml = '''
<?xml version="1.0" encoding="UTF-8" ?>
<myanimelist>
  <anime>
    <series_animedb_id>101</series_animedb_id>
    <series_title><![CDATA[Show <!-- not a comment --> Title]]></series_title>
    <my_comments><![CDATA[Watch out for </anime> and </my_comments> and <!-- hidden --> tags!]]></my_comments>
    <my_status>Completed</my_status>
    <my_score>9</my_score>
    <my_tags><![CDATA[tag1, tag2]]></my_tags>
  </anime>
  <anime>
    <series_animedb_id>102</series_animedb_id>
    <series_title><![CDATA[Second <!-- unclosed]]></series_title>
    <my_status>Watching</my_status>
  </anime>
  <anime>
    <series_animedb_id>103</series_animedb_id>
    <series_title><![CDATA[Third --> still alive]]></series_title>
    <my_status>Plan to Watch</my_status>
  </anime>
</myanimelist>''';

      final doc = MalXmlReader.parse(xml);
      expect(doc.invalid, 0);
      expect(doc.anime, hasLength(3));

      final first = doc.anime[0];
      expect(first.id, 101);
      expect(first.title, 'Show <!-- not a comment --> Title');
      expect(first.comments, 'Watch out for </anime> and </my_comments> and <!-- hidden --> tags!');
      expect(first.status, 'completed');
      expect(first.score, 9);
      expect(first.tags, ['tag1', 'tag2']);

      expect(doc.anime[1].id, 102);
      expect(doc.anime[1].title, 'Second <!-- unclosed');
      expect(doc.anime[2].id, 103);
      expect(doc.anime[2].title, 'Third --> still alive');
    });

    test('rejects oversized gzip payloads exceeding the 50 MB cap', () {
      // 51 MB of zeros compresses to ~50 KB; decoding must throw instead of OOMing.
      final oversized = Uint8List(51 * 1024 * 1024);
      final bomb = Uint8List.fromList(gzip.encode(oversized));
      expect(bomb.length, lessThan(200 * 1024));
      expect(() => MalXmlReader.decodeBytes(bomb), throwsFormatException);
    });

    test('does not retry 404/400 errors whose message mentions 500 or 429 in non-status text',
        () async {
      var calls500 = 0;
      var calls429 = 0;
      final importer = MalXmlImporter(
        saveAnime: (e) async {
          if (e.id == 500) {
            calls500++;
            throw Exception('Anime 500 not found: 404');
          }
          if (e.id == 429) {
            calls429++;
            throw Exception('Entry 429 rejected');
          }
        },
        pause: (_) async {},
      );

      final doc = MalXmlDocument(
        anime: const [
          MalXmlEntry(id: 500, isAnime: true, status: 'watching'),
          MalXmlEntry(id: 429, isAnime: true, status: 'watching'),
        ],
      );
      final result = await importer.run(doc, overwrite: true);
      expect(result.failed, 2);
      expect(calls500, 1);
      expect(calls429, 1);
    });

    test('retries explicit 5xx HTTP status errors and parses large existingIds via compute',
        () async {
      var attempts = 0;
      final bigData = [
        for (var i = 1; i <= 800; i++)
          {'node': {'id': i, 'title': 'Anime title padding for compute threshold $i'}},
      ];
      final bigBody = jsonEncode({'data': bigData});
      expect(bigBody.length, greaterThan(32 * 1024));

      final importer = MalXmlImporter(
        get: (_) async => http.Response(bigBody, 200),
        saveAnime: (e) async {
          if (++attempts < 2) throw Exception('Failed to update list status: 503');
        },
        pause: (_) async {},
      );

      final ids = await importer.existingIds(isAnime: true);
      expect(ids, hasLength(800));
      expect(ids.contains(800), isTrue);

      final doc = MalXmlDocument(
        anime: const [
          MalXmlEntry(id: 1, isAnime: true, status: 'watching'),
          MalXmlEntry(id: 9999, isAnime: true, status: 'watching'),
        ],
      );
      final result = await importer.run(doc, overwrite: false);
      expect(result.skipped, 1);
      expect(result.saved, 1);
      expect(result.failed, 0);
      expect(attempts, 2);
    });

    test('HttpUpdateDownloader rejects http://github.com (non-https)', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('ok', 200);
      });
      final downloader = HttpUpdateDownloader(client: client);
      await expectLater(
        downloader.fetchText(Uri.parse('http://github.com/goddivor/mywatchlist/releases/download/v1/a.sha1')),
        throwsA(isA<HttpException>()),
      );
      expect(calls, 0);
      client.close();
    });
  });
}
