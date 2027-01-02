import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/data/repositories/entry_write_queue_repository.dart';
import 'package:mywatchlist/data/repositories/work_identity_repository.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/diagnostics_screen.dart';
import 'package:mywatchlist/widgets/common/battery_hint_sheet.dart';
import 'package:mywatchlist/widgets/common/crash_recovery_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/pump_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    await S.load(const Locale('en'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('CrashRecovery', () {
    test('redacts OAuth tokens, cookies, and client secrets from error text', () {
      const raw =
          'HTTP 401 Authorization: Bearer eyJhbGciOi.secret.token '
          'access_token=abc123&refresh_token=xyz789&client_secret=supersecret '
          'cookie=MALHLOGSESSID=topsecret';
      final redacted = CrashRecovery.redactSensitive(raw);

      expect(redacted, isNot(contains('eyJhbGciOi')));
      expect(redacted, isNot(contains('abc123')));
      expect(redacted, isNot(contains('xyz789')));
      expect(redacted, isNot(contains('supersecret')));
      expect(redacted, isNot(contains('topsecret')));
      expect(redacted, contains('[REDACTED]'));
    });

    testWidgets('CrashRecoveryWidget renders redacted summary and invokes actions',
        (tester) async {
      var retried = false;
      var cleared = false;

      await pumpInApp(
        tester,
        CrashRecoveryWidget(
          details: FlutterErrorDetails(
            exception: Exception('Failed with Bearer secret_token_123'),
          ),
          onRetry: () => retried = true,
          onClearCacheAndRestart: () async => cleared = true,
        ),
      );
      await tester.pump();

      expect(find.text(S.current.Are_Crash_Title), findsOneWidget);
      expect(find.textContaining('secret_token_123'), findsNothing);
      expect(find.textContaining('[REDACTED]'), findsOneWidget);

      await tester.tap(find.text(S.current.Are_Crash_Retry));
      expect(retried, isTrue);

      await tester.tap(find.text(S.current.Are_Crash_Clear_Restart));
      await tester.pump();
      expect(cleared, isTrue);
    });
  });

  group('BatteryHintSheet', () {
    testWidgets('opens battery settings via MethodChannel and marks dismissed',
        (tester) async {
      const channel = MethodChannel('com.teen.mywatchlist/test_battery');
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'isIgnoringBatteryOptimizations') return false;
        if (call.method == 'openBatteryOptimizationSettings') return true;
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final service = BatteryOptimizationService(
        channel: channel,
        isAndroidOverride: true,
      );
      expect(await service.isIgnoringOptimizations(), isFalse);

      await pumpInApp(tester, BatteryHintSheet(service: service));
      await tester.pump();

      expect(find.text(S.current.Are_Battery_Title), findsOneWidget);
      await tester.tap(find.text(S.current.Are_Battery_Open_Settings));
      await tester.pumpAndSettle();

      expect(calls, contains('openBatteryOptimizationSettings'));
      expect(await service.isDismissed(), isTrue);
    });
  });

  group('DiagnosticsGroups', () {
    testWidgets('displays SQLite table counts, QueryCache stats, and outbox summary',
        (tester) async {
      late AppDatabase db;
      late QueryCache cache;
      late EntryWriteQueueRepository queue;

      await tester.runAsync(() async {
        db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
        cache = QueryCache(database: db);
        cache.putMemory<String>('sample', 'ok');
        final identity = WorkIdentityRepository(database: db);
        queue = EntryWriteQueueRepository(database: db, identity: identity);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DiagnosticsGroups(
                database: db,
                queryCache: cache,
                writeQueue: queue,
              ),
            ),
          ),
        ),
      );
      // The SQLite reads run on real time: wait for the table rows (not a
      // fixed delay, which fails on a busy machine).
      for (var i = 0; i < 60 && find.text('works').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text(S.current.Are_Diag_Sec_Sqlite), findsOneWidget);
      expect(find.text('works'), findsOneWidget);
      expect(find.text('pending_writes'), findsOneWidget);

      await tester.runAsync(() async {
        await queue.dispose();
        await db.close();
      });
    });
  });
}
