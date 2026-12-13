import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Answers one request of a `RecordingDio`.
typedef DioReply = ResponseBody Function(RequestOptions options, String body);

/// A Dio whose adapter records every request and answers through `reply` —
/// the repository seam under test stays pure Dart.
class RecordingDio {
  RecordingDio(DioReply reply) : dio = Dio() {
    dio.httpClientAdapter = _Adapter(reply, requests);
  }

  final Dio dio;
  final List<({RequestOptions options, String body})> requests =
      <({RequestOptions options, String body})>[];
}

/// A JSON reply with [status].
ResponseBody jsonReply(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: <String, List<String>>{
    Headers.contentTypeHeader: <String>[Headers.jsonContentType],
  },
);

class _Adapter implements HttpClientAdapter {
  _Adapter(this._reply, this._requests);

  final DioReply _reply;
  final List<({RequestOptions options, String body})> _requests;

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
    _requests.add((options: options, body: body));
    return _reply(options, body);
  }

  @override
  void close({bool force = false}) {}
}
