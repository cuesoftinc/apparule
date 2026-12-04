import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

typedef StubReply = ResponseBody Function(RequestOptions options, String body);

/// A recording Dio adapter: repositories are tested at their seam, pure Dart.
class StubAdapter implements HttpClientAdapter {
  StubAdapter(this._reply);

  final StubReply _reply;
  final List<({RequestOptions options, String body})> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = <int>[
      if (requestStream != null)
        for (final chunk in await requestStream.toList()) ...chunk,
    ];
    final body = utf8.decode(bytes);
    requests.add((options: options, body: body));
    return _reply(options, body);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody stubJson(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);
