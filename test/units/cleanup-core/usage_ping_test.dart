import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/services/usage/usage_ping.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late int calls;
  late UsagePing ping;

  setUp(() {
    calls = 0;
    ping = UsagePing(
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
      baseUrl: 'https://example.invalid',
    );
  });

  Future<bool> send() => ping.maybeSend(
        version: '1.0.0',
        platform: 'android',
        locale: 'en',
        trackers: const [],
      );

  test('on by default outside the F-Droid build', () async {
    SharedPreferences.setMockInitialValues({});
    expect(UsagePing.isEnabled(await SharedPreferences.getInstance()), isTrue);
    expect(await send(), isTrue);
    expect(calls, 1);
  });

  test('turned off, nothing is sent', () async {
    SharedPreferences.setMockInitialValues({});
    await UsagePing.setEnabled(await SharedPreferences.getInstance(), false);
    expect(await send(), isFalse);
    expect(calls, 0);
  });
}
