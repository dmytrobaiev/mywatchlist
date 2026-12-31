import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/data/cache/bookmarks.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/settings/views/backup_settings.dart';
import 'package:mywatchlist/ui/features/settings/views/storage_settings.dart';
import 'package:mywatchlist/data/services/list_export/mal_xml_import.dart';
import 'package:mywatchlist/data/services/notifications/notification_backend.dart';
import 'package:mywatchlist/data/services/notifications/notification_service.dart';
import 'package:mywatchlist/ui/core/utils/app_restart.dart';
import 'package:mywatchlist/ui/core/utils/file_service.dart';
import 'package:mywatchlist/ui/core/utils/gallery_saver.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/calendar_export.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/calendar_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNotificationBackend implements NotificationBackend {
  int cancelAllCalls = 0;

  @override
  bool get isSupported => true;

  @override
  Future<void> init(void Function(String? payload) onTap) async {}

  @override
  Future<String?> launchPayload() async => null;

  @override
  Future<NotificationPermissions> permissions() async =>
      const NotificationPermissions();

  @override
  Future<NotificationPermissions> requestPermissions() async =>
      const NotificationPermissions();

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
  }

  @override
  Future<void> schedule(
    PlannedNotification notification,
    NotificationLook look,
  ) async {}

  @override
  Future<int> pendingCount() async => 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const galleryChannel = MethodChannel('com.teen.mywatchlist/gallery');
  const appChannel = MethodChannel('com.teen.mywatchlist/app');
  const permissionChannel =
      MethodChannel('flutter.baseflow.com/permissions/methods');

  group('FileStorage.writeFile & CalendarExporter (F-17)', () {
    late List<MethodCall> galleryCalls;
    late List<MethodCall> permissionCalls;

    setUp(() {
      galleryCalls = [];
      permissionCalls = [];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(galleryChannel, (call) async {
        galleryCalls.add(call);
        if (call.method == 'saveFile') {
          return 'content://media/external/downloads/42';
        }
        return null;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionChannel, (call) async {
        permissionCalls.add(call);
        return 1;
      });
    });

    tearDown(() {
      FileStorage.isAndroid = () => !Platform.isLinux && Platform.isAndroid;
      FileStorage.androidSdkInt = () async => null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(galleryChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionChannel, null);
    });

    test('writes JSON backup via saveFile with application/json and zero permission prompts on API 29+',
        () async {
      FileStorage.isAndroid = () => true;
      FileStorage.androidSdkInt = () async => 29;

      final uri = await FileStorage.writeFile(
        '{"app":"mywatchlist","format":1}',
        'mywatchlist_backup_2026-12-02_1000.json',
      );

      expect(uri, 'content://media/external/downloads/42');
      expect(permissionCalls, isEmpty);
      expect(galleryCalls, hasLength(1));
      final call = galleryCalls.single;
      expect(call.method, 'saveFile');
      final args = Map<String, Object?>.from(call.arguments as Map);
      expect(args['name'], 'mywatchlist_backup_2026-12-02_1000.json');
      expect(args['mimeType'], 'application/json');
      expect(utf8.decode(args['bytes'] as Uint8List),
          '{"app":"mywatchlist","format":1}');
    });

    test('writes .ics file via saveFile with text/calendar and optional subfolder on API 33',
        () async {
      FileStorage.isAndroid = () => true;
      FileStorage.androidSdkInt = () async => 33;

      final uri = await FileStorage.writeFile(
        'BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n',
        'Frieren_calendar.ics',
        subfolder: 'MyWatchList',
      );

      expect(uri, 'content://media/external/downloads/42');
      expect(permissionCalls, isEmpty);
      final args = Map<String, Object?>.from(galleryCalls.single.arguments as Map);
      expect(args['name'], 'Frieren_calendar.ics');
      expect(args['mimeType'], 'text/calendar');
      expect(args['subfolder'], 'MyWatchList');
      expect(
        utf8.decode(args['bytes'] as Uint8List),
        'BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n',
      );
    });

    test('CalendarExporter.saveIcs routes through saveFile with text/calendar',
        () async {
      await initializeDateFormatting('en');
      await S.load(const Locale('en'));
      FileStorage.isAndroid = () => true;
      FileStorage.androidSdkInt = () async => 33;

      final entry = CalendarEntry(
        malId: 52991,
        title: 'Frieren',
        imageUrl: '',
        episode: 1,
        airingAt: DateTime.utc(2026, 12, 5, 14, 0),
        numEpisodes: 28,
      );

      final ok = await CalendarExporter.saveIcs(entry);
      expect(ok, isTrue);
      expect(galleryCalls, hasLength(1));
      expect(galleryCalls.single.method, 'saveFile');
      final args = Map<String, Object?>.from(galleryCalls.single.arguments as Map);
      expect(args['mimeType'], 'text/calendar');
      expect(args['name'], 'Frieren_calendar.ics');
      expect(utf8.decode(args['bytes'] as Uint8List), contains('BEGIN:VCALENDAR'));
    });

    test('non-Android writeFile writes UTF-8 content to documentsDir', () async {
      final tempDir = await Directory.systemTemp.createTemp('mwl_file_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      FileStorage.isAndroid = () => false;
      FileStorage.documentsDir = () async => tempDir;

      final path = await FileStorage.writeFile('{"ok":true}', 'backup.json');
      expect(galleryCalls, isEmpty);
      expect(await File(path).readAsString(), '{"ok":true}');
    });
  });

  group('GallerySaver.saveImageBytes (F-17)', () {
    late List<MethodCall> galleryCalls;
    late List<MethodCall> permissionCalls;

    setUp(() {
      galleryCalls = [];
      permissionCalls = [];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(galleryChannel, (call) async {
        galleryCalls.add(call);
        if (call.method == 'saveImage') return true;
        return null;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionChannel, (call) async {
        permissionCalls.add(call);
        return 1;
      });
    });

    tearDown(() {
      GallerySaver.isAndroid = () => !Platform.isLinux && Platform.isAndroid;
      GallerySaver.androidSdkInt = () async => null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(galleryChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionChannel, null);
    });

    test('sends PNG, JPEG, and WebP bytes with matching MIME types and no permission prompt on API 29+',
        () async {
      GallerySaver.isAndroid = () => true;
      GallerySaver.androidSdkInt = () async => 33;

      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      expect(await GallerySaver.savePng(bytes, 'graph_1'), isTrue);
      expect(await GallerySaver.saveImageBytes(bytes, 'cover.jpg'), isTrue);
      expect(
        await GallerySaver.saveImageBytes(
          bytes,
          'banner.webp',
          mimeType: 'image/webp',
          album: 'CustomAlbum',
        ),
        isTrue,
      );

      expect(permissionCalls, isEmpty);
      expect(galleryCalls, hasLength(3));

      final pngArgs = Map<String, Object?>.from(galleryCalls[0].arguments as Map);
      expect(galleryCalls[0].method, 'saveImage');
      expect(pngArgs['name'], 'graph_1.png');
      expect(pngArgs['mimeType'], 'image/png');
      expect(pngArgs['album'], 'MyWatchList');

      final jpgArgs = Map<String, Object?>.from(galleryCalls[1].arguments as Map);
      expect(jpgArgs['name'], 'cover.jpg');
      expect(jpgArgs['mimeType'], 'image/jpeg');

      final webpArgs = Map<String, Object?>.from(galleryCalls[2].arguments as Map);
      expect(webpArgs['name'], 'banner.webp');
      expect(webpArgs['mimeType'], 'image/webp');
      expect(webpArgs['album'], 'CustomAlbum');
    });
  });

  group('AppRestart (F-08)', () {
    late List<MethodCall> appCalls;

    setUp(() async {
      await S.load(const Locale('en'));
      appCalls = [];
      AppRestart.debugRestartOverride = null;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(appChannel, (call) async {
        appCalls.add(call);
        if (call.method == 'restart') return true;
        return null;
      });
    });

    tearDown(() {
      AppRestart.isAndroid = () => !Platform.isLinux && Platform.isAndroid;
      AppRestart.debugRestartOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(appChannel, null);
    });

    testWidgets('on Android invokes com.teen.mywatchlist/app restart channel',
        (tester) async {
      AppRestart.isAndroid = () => true;

      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => AppRestart.restart(context),
              child: const Text('Restart'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('Restart'));
      await tester.pumpAndSettle();

      expect(appCalls, hasLength(1));
      expect(appCalls.single.method, 'restart');
      expect(find.text(S.current.App_Restart_Required_Body), findsNothing);
    });

    testWidgets(
        'on non-Android shows non-dismissible localized modal blocking outside tap and back navigation',
        (tester) async {
      AppRestart.isAndroid = () => false;

      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigatorKey,
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => AppRestart.restart(context),
              child: const Text('Restart'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('Restart'));
      await tester.pumpAndSettle();

      expect(appCalls, isEmpty);
      expect(find.text(S.current.App_Restart_Required_Title), findsOneWidget);
      expect(find.text(S.current.App_Restart_Required_Body), findsOneWidget);

      // Tapping outside on the barrier must NOT dismiss the dialog.
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text(S.current.App_Restart_Required_Body), findsOneWidget);

      // Back navigation (maybePop / PopScope) must NOT dismiss the dialog.
      await navigatorKey.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(navigatorKey.currentState!.canPop(), isTrue);
      expect(find.text(S.current.App_Restart_Required_Body), findsOneWidget);

      // System back route dispatch must also NOT dismiss the dialog.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(navigatorKey.currentState!.canPop(), isTrue);
      expect(find.text(S.current.App_Restart_Required_Body), findsOneWidget);
    });

    test('French locale loads App_Restart_Required strings', () async {
      await S.load(const Locale('fr', 'FR'));
      expect(S.current.App_Restart_Required_Title, 'Redémarrage requis');
      expect(
        S.current.App_Restart_Required_Body,
        contains('Fermez et rouvrez'),
      );
      await S.load(const Locale('en'));
    });
  });

  group('Erase all (F-08)', () {
    late NotificationService originalNotificationService;

    setUp(() {
      originalNotificationService = NotificationService.instance;
    });

    tearDown(() {
      NotificationService.instance = originalNotificationService;
      AppRestart.debugRestartOverride = null;
    });

    testWidgets(
        'StorageSettingsPage erase-all calls NotificationService.cancelAll, cancelWorkmanager, and AppRestart',
        (tester) async {
      await S.load(const Locale('en'));
      SharedPreferences.setMockInitialValues({'font_family': 'Lato'});
      Bookmarks.store = BookmarkStore();

      final tempDir = Directory.systemTemp.createTempSync('mwl_erase_test_');
      final originalTempDir = AppStorage.tempDir;
      final originalCancelWorkmanager = AppStorage.cancelWorkmanager;
      addTearDown(() {
        AppStorage.tempDir = originalTempDir;
        AppStorage.cancelWorkmanager = originalCancelWorkmanager;
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final events = <String>[];
      final restartDone = Completer<void>();
      final fakeBackend = _FakeNotificationBackend();
      NotificationService.instance = NotificationService(backend: fakeBackend);
      AppStorage.tempDir = () async => tempDir;
      AppStorage.cancelWorkmanager = () async {
        events.add('workmanager_cancelAll');
      };
      AppRestart.debugRestartOverride = (context) async {
        events.add('app_restart');
        if (!restartDone.isCompleted) restartDone.complete();
      };

      await tester.pumpWidget(const MaterialApp(home: StorageSettingsPage()));
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      }

      // Scroll down to reveal the Erase All Data tile.
      await tester.scrollUntilVisible(
        find.text(S.current.Sto_Erase),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      await tester.tap(find.text(S.current.Sto_Erase));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Confirm erase in the dialog. Avoid pumpAndSettle after confirm because the
      // erase tile intentionally keeps its spinner visible until process restart.
      await tester.tap(find.text(S.current.Sto_Erase_Confirm));
      await tester.pump();
      for (var i = 0; i < 60 && !restartDone.isCompleted; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      expect(restartDone.isCompleted, isTrue, reason: 'AppRestart should be invoked after eraseAll');

      expect(fakeBackend.cancelAllCalls, 1);
      expect(events, ['workmanager_cancelAll', 'app_restart']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('font_family'), isNull);
    });
  });

  group('MAL XML import progress dialog (F-19b)', () {
    testWidgets(
        'dismisses dialog and keeps ValueNotifier alive during exit animation on completion',
        (tester) async {
      await S.load(const Locale('en'));
      final completer = Completer<MalXmlImportResult>();
      MalXmlImportResult? outcome;

      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                outcome = await runMalXmlImportWithProgress(
                  context,
                  total: 5,
                  run: ({required onProgress, required isCancelled}) async {
                    onProgress(2, 5);
                    return completer.future;
                  },
                );
              },
              child: const Text('Import'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('Import'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(MalXmlProgressDialog), findsOneWidget);

      completer.complete(
        const MalXmlImportResult(saved: 5, skipped: 0, failed: 0, total: 5),
      );
      // Pump mid-exit-animation frames before settling to ensure progress notifier is not
      // disposed prematurely while MalXmlProgressDialog is still detaching.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(MalXmlProgressDialog), findsNothing);
      expect(outcome?.saved, 5);
    });

    testWidgets(
        'dismisses dialog in finally and disposes notifier safely when run throws',
        (tester) async {
      await S.load(const Locale('en'));
      final completer = Completer<MalXmlImportResult>();
      MalXmlImportResult? outcome =
          const MalXmlImportResult(saved: 1, skipped: 0, failed: 0, total: 1);

      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                outcome = await runMalXmlImportWithProgress(
                  context,
                  total: 3,
                  run: ({required onProgress, required isCancelled}) async {
                    onProgress(1, 3);
                    return completer.future;
                  },
                );
              },
              child: const Text('Import'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('Import'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(MalXmlProgressDialog), findsOneWidget);

      completer.completeError(StateError('unexpected XML crash'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(MalXmlProgressDialog), findsNothing);
      expect(outcome, isNull);
    });
  });

  group('scanTempDir per-entry FileSystemException resilience (F-64b)', () {
    test('skips unreadable subdirectory and still counts sibling files and image cache',
        () async {
      final root = await Directory.systemTemp.createTemp('mwl_scan_temp_');
      final blockedDir = Directory('${root.path}/unreadable_dir');
      addTearDown(() async {
        if (await blockedDir.exists()) {
          await Process.run('chmod', ['700', blockedDir.path]);
        }
        if (await root.exists()) {
          await root.delete(recursive: true);
        }
      });

      final imageDir = Directory('${root.path}/libCachedImageData')..createSync();
      File('${imageDir.path}/a.png').writeAsBytesSync(List.filled(100, 1));
      File('${root.path}/other.tmp').writeAsBytesSync(List.filled(250, 2));

      final otherSub = Directory('${root.path}/nested')..createSync();
      File('${otherSub.path}/b.tmp').writeAsBytesSync(List.filled(50, 3));

      blockedDir.createSync();
      File('${blockedDir.path}/secret.tmp').writeAsBytesSync(List.filled(999, 4));
      final chmod = await Process.run('chmod', ['000', blockedDir.path]);
      expect(chmod.exitCode, 0);

      final result = scanTempDir(root.path);
      expect(result.images, 100);
      expect(result.other, 300);
    });
  });
}
