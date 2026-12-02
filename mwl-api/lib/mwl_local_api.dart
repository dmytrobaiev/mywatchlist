import 'dart:convert';

import 'package:shelf/shelf.dart';

import 'handlers/handler_core.dart';

/// Sets up the Shelf pipeline for the MWL local API server.
class MwlLocalApi {
  static Handler get handler => createHandler();

  static Handler createHandler({HandlerCore? handlerCore}) {
    final core = handlerCore ?? HandlerCore();

    return const Pipeline()
        .addMiddleware(logRequests())
        .addMiddleware(_getOnlyMiddleware)
        .addHandler(core.handleRequest);
  }

  static Handler _getOnlyMiddleware(Handler innerHandler) {
    return (Request request) {
      if (request.method != 'GET') {
        return Response(
          405,
          body: jsonEncode({
            'error': true,
            'status': 405,
            'message': 'Method Not Allowed',
          }),
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'Allow': 'GET',
          },
        );
      }
      return innerHandler(request);
    };
  }
}
