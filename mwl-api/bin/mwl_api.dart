import 'dart:io';

import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:mwl_api/handlers/environment.dart';
import 'package:mwl_api/mwl_local_api.dart';

/// Standalone MWL API server entry point.
///
/// Run with: `dart run bin/mwl_api.dart`
/// Listens on `HOST:PORT` (defaults to `127.0.0.1:8080`).
void main() async {
  // Initialize environment from system env vars
  Environment.i.initFromEnv();

  final handler = MwlLocalApi.handler;
  final parsedPort = int.tryParse(Platform.environment['PORT'] ?? '8080');
  final port =
      (parsedPort != null && parsedPort >= 1 && parsedPort <= 65535)
          ? parsedPort
          : 8080;
  final rawHost = (Platform.environment['HOST'] ?? '').trim();
  final Object host = rawHost.isEmpty ? InternetAddress.loopbackIPv4 : rawHost;
  final server = await shelf_io.serve(handler, host, port);

  print('MWL API server running at http://${server.address.host}:${server.port}');
}
