import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';

/// One request the fake Simkl saw.
class Seen {
  final String method;
  final Uri url;
  final Object? body;
  final bool? idempotent;
  final Duration? timeout;
  Seen(this.method, this.url, this.body, this.idempotent, this.timeout);
  String get path => url.path;
}

/// Fake signed-in Simkl answering by path; a route may return a [Future] to hold the answer.
/// Never touches a real account.
class FakeSimklServer {
  final FutureOr<Object?> Function(Seen request) answer;
  final List<Seen> seen = [];
  int Function(Seen request) status;

  FakeSimklServer(this.answer, {int Function(Seen request)? status}) : status = status ?? ((_) => 200);

  late final SimklClient client = SimklClient(
    timedAuth: (send, {idempotent, timeout}) async => send(_Client(this, idempotent, timeout), 'token'),
    publicGet: (uri, headers) async {
      final r = Seen('GET', uri, null, null, null);
      seen.add(r);
      return http.Response(jsonEncode(await answer(r)), status(r));
    },
    clientId: () => 'cid',
    appVersion: () async => '1.0.0',
  );

  List<String> get paths => [for (final s in seen) s.path];
  int count(String path) => seen.where((s) => s.path == path).length;
}

class _Client extends http.BaseClient {
  _Client(this.server, this.idempotent, this.timeout);
  final FakeSimklServer server;
  final bool? idempotent;
  final Duration? timeout;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    Object? body;
    if (request is http.Request && request.body.isNotEmpty) body = jsonDecode(request.body);
    final r = Seen(request.method, request.url, body, idempotent, timeout);
    server.seen.add(r);
    final data = await server.answer(r);
    final bytes = utf8.encode(data is String ? data : jsonEncode(data));
    return http.StreamedResponse(Stream.value(bytes), server.status(r), headers: {'content-type': 'application/json'});
  }
}

Map<String, dynamic> listItem(int id, String status, {int watched = 0, int total = 12}) => {
      'status': status,
      'watched_episodes_count': watched,
      'total_episodes_count': total,
      'not_aired_episodes_count': 0,
      'show': {
        'title': 'Title $id',
        'ids': {'simkl': id},
      },
    };
