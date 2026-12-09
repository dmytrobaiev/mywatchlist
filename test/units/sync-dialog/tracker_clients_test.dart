import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/widgets/user/sync/sync_entry.dart';
import 'package:mywatchlist/widgets/user/sync/sync_errors.dart';
import 'package:mywatchlist/widgets/user/sync/tracker_clients.dart';

/// Sender over a [MockClient]: fakes only, nothing reaches a tracker.
AuthSender senderFor(
  Future<http.Response> Function(http.Request) handler, {
  bool signedIn = true,
}) {
  final client = MockClient(handler);
  return (send, {idempotent}) async =>
      signedIn ? send(client, 'token') : null;
}

http.Response json200(Object body) => http.Response(jsonEncode(body), 200,
    headers: {'content-type': 'application/json'});

void main() {
  group('AniList', () {
    test('reads the entry with decimal scores and fuzzy dates', () async {
      late http.Request seen;
      final client = AnilistEntryClient(
        auth: senderFor((r) async {
          seen = r;
          return json200({
            'data': {
              'Media': {
                'mediaListEntry': {
                  'id': 9,
                  'status': 'CURRENT',
                  'score': 7.5,
                  'progress': 4,
                  'progressVolumes': 1,
                  'repeat': 2,
                  'notes': 'hi',
                  'startedAt': {'year': 2020, 'month': 2, 'day': null},
                  'completedAt': {'year': null, 'month': null, 'day': null},
                }
              }
            }
          });
        }),
      );
      final e = (await client.read('123', isAnime: true))!;
      expect(e.status, 'watching');
      expect(e.score, 7.5);
      expect(e.progress, 4);
      expect(e.repeat, 2);
      expect(e.startDate, '2020-02');
      expect(e.finishDate, isNull);
      expect(e.entryId, '9');
      final sent = jsonDecode(seen.body) as Map;
      expect(sent['query'], contains('POINT_10_DECIMAL'));
      expect(seen.headers['Authorization'], 'Bearer token');
    });

    test('a media that is not on the list reads as null', () async {
      final client = AnilistEntryClient(
          auth: senderFor((_) async => json200({
                'data': {
                  'Media': {'mediaListEntry': null}
                }
              })));
      expect(await client.read('1', isAnime: false), isNull);
    });

    test('writes the score as scoreRaw so decimals survive', () async {
      late Map vars;
      final client = AnilistEntryClient(
        auth: senderFor((r) async {
          vars = (jsonDecode(r.body) as Map)['variables'] as Map;
          return json200({
            'data': {
              'SaveMediaListEntry': {
                'id': 1,
                'status': 'COMPLETED',
                'score': 7.5,
                'progress': 12
              }
            }
          });
        }),
      );
      final saved = await client.write(
        '5',
        const SyncEntry(
            status: 'completed',
            score: 7.5,
            progress: 12,
            startDate: '2020-02-03'),
        isAnime: true,
      );
      expect(vars['mediaId'], 5);
      expect(vars['status'], 'COMPLETED');
      expect(vars['scoreRaw'], 75);
      expect(vars['progress'], 12);
      expect(vars['startedAt'], {'year': 2020, 'month': 2, 'day': 3});
      expect(vars.containsKey('completedAt'), isFalse);
      expect(vars.containsKey('notes'), isFalse);
      expect(saved.score, 7.5);
    });

    test('finds the AniList media by MAL id', () async {
      late Map vars;
      final client = AnilistEntryClient(
        auth: senderFor((r) async {
          vars = (jsonDecode(r.body) as Map)['variables'] as Map;
          return json200({
            'data': {
              'Media': {'id': 777}
            }
          });
        }),
      );
      expect(await client.findByMalId(5114, isAnime: false), '777');
      expect(vars, {'mal': 5114, 'type': 'MANGA'});
    });

    test('no session raises SyncAuthRequired', () async {
      final client = AnilistEntryClient(
          auth: senderFor((_) async => json200({}), signedIn: false));
      expect(() => client.read('1', isAnime: true),
          throwsA(isA<SyncAuthRequired>()));
    });

    test('an HTTP error raises SyncRequestFailed', () async {
      final client = AnilistEntryClient(
          auth: senderFor((_) async => http.Response('nope', 500)));
      expect(() => client.read('1', isAnime: true),
          throwsA(isA<SyncRequestFailed>()));
    });
  });
}
