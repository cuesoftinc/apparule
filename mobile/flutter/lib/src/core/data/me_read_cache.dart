import 'dart:async';

import 'package:dio/dio.dart';

/// One `GET /api/v1/me` serves every reader that asks within [reuseFor] of
/// it (N250). The age, body and parent approval gates, the kept-session
/// check, the shell's account and the profile each read the account; a
/// signed-in launch sent it six times, each one also queueing on the API's
/// small database pool.
///
/// A read already on the wire is joined, and its answer is handed out again
/// until [reuseFor] has passed. Only an answer for the token and language
/// the request carries is reused, so a sign-in, sign-out, new token or new
/// language reads again. Any
/// write (every method but GET), and any request the API refuses, drops the
/// kept answer at its start and at its end, so a read after a change to the
/// account (age, body, roles, profile) or after a refusal that names the
/// account's state (a parent's approval pending, an ended session) always
/// reaches the API. A failed read is never kept. A person asking again (a
/// pull to refresh, a "check again", the app coming back to the foreground)
/// calls [forgetAnswers], so a change made elsewhere (a parent's approval
/// sent from another phone) is read at once.
class MeReadCache extends Interceptor {
  MeReadCache({
    this.reuseFor = const Duration(seconds: 10),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const String path = '/api/v1/me';
  static const String _leadKey = 'me_read_cache_lead';

  /// How long an answer is handed out again after it arrives.
  final Duration reuseFor;
  final DateTime Function() _now;
  _Read? _read;

  /// Forgets the kept answer, so the next read reaches the API.
  void drop() => _read = null;

  static int _asked = 0;

  /// Forgets every client's kept answer and the reads already on the wire,
  /// so the next read reaches the API: called where a person asks for a
  /// fresh look.
  static void forgetAnswers() => _asked++;

  /// Whom the answer is for: the token, and the language it is read in.
  static String _keyOf(RequestOptions options) =>
      '${options.headers['Authorization']}|'
      '${options.headers['Accept-Language']}';

  static bool _isMeRead(RequestOptions options) =>
      options.method == 'GET' && options.uri.path == path;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (!_isMeRead(options)) {
      if (options.method != 'GET') drop();
      handler.next(options);
      return;
    }
    // The read this cache sent, sent again (the client's retry of a dead
    // connection): it goes to the network.
    if (options.extra[_leadKey] != null) {
      handler.next(options);
      return;
    }
    final key = _keyOf(options);
    final kept = _read;
    if (kept != null &&
        kept.key == key &&
        kept.asked == _asked &&
        kept.usable(_now(), reuseFor)) {
      unawaited(
        kept.answer.future.then(
          (response) => handler.resolve(_answerFor(response, options)),
          onError: (Object error) => handler.reject(
            error is DioException
                ? error.copyWith(requestOptions: options)
                : DioException(requestOptions: options, error: error),
          ),
        ),
      );
      return;
    }
    final read = _Read(key, _asked);
    _read = read;
    options.extra[_leadKey] = read;
    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    final options = response.requestOptions;
    if (options.method != 'GET') drop();
    final read = options.extra[_leadKey];
    if (read is _Read && !read.answer.isCompleted) {
      read
        ..at = _now()
        ..answer.complete(response);
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final options = err.requestOptions;
    final read = options.extra[_leadKey];
    if (read is _Read) {
      if (!read.answer.isCompleted) {
        read.answer.completeError(err);
        // Joined readers take the error; nothing hangs on an unread future.
        unawaited(read.answer.future.then<void>((_) {}, onError: (_) {}));
      }
      // A failed read is not kept.
      if (identical(_read, read)) drop();
    }
    // A write, or a refusal that may name a changed account.
    if (options.method != 'GET' || err.response != null) drop();
    handler.next(err);
  }

  /// The kept answer as a response to [options]: its own copy of the body,
  /// so no reader changes what another reads.
  static Response<dynamic> _answerFor(
    Response<dynamic> response,
    RequestOptions options,
  ) => Response<dynamic>(
    data: _copy(response.data),
    requestOptions: options,
    statusCode: response.statusCode,
    statusMessage: response.statusMessage,
    headers: response.headers,
    extra: Map<String, dynamic>.of(response.extra),
  );

  static Object? _copy(Object? value) => switch (value) {
    final Map<dynamic, dynamic> map => <String, dynamic>{
      for (final entry in map.entries) '${entry.key}': _copy(entry.value),
    },
    final List<dynamic> list => <dynamic>[for (final item in list) _copy(item)],
    _ => value,
  };
}

class _Read {
  _Read(this.key, this.asked);

  final String key;

  /// The [MeReadCache.forgetAnswers] count when the read was sent.
  final int asked;
  final Completer<Response<dynamic>> answer = Completer<Response<dynamic>>();

  /// When the answer arrived; null while the read is on the wire.
  DateTime? at;

  bool usable(DateTime now, Duration reuseFor) {
    final arrived = at;
    return arrived == null || now.difference(arrived) < reuseFor;
  }
}
