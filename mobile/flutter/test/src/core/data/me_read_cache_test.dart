import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/core/data/me_read_cache.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// A network that holds each answer until the test releases it.
class _Network implements HttpClientAdapter {
  final List<RequestOptions> sent = <RequestOptions>[];
  final List<Completer<ResponseBody>> pending = <Completer<ResponseBody>>[];
  int status = 200;

  int get meReads => sent
      .where((o) => o.method == 'GET' && o.uri.path == MeReadCache.path)
      .length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    sent.add(options);
    final answer = Completer<ResponseBody>();
    pending.add(answer);
    return answer.future;
  }

  void answerAll([Object? body]) {
    for (final answer in pending) {
      answer.complete(
        ResponseBody.fromString(
          jsonEncode(
            body ?? <String, Object?>{'id': 'acct-1', 'n': sent.length},
          ),
          status,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        ),
      );
    }
    pending.clear();
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Network network;
  late Dio dio;
  late DateTime now;
  late String token;
  late String language;

  setUp(() {
    network = _Network();
    now = DateTime(2026, 12, 15, 9);
    token = 'one';
    language = 'en';
    dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = network
      ..interceptors.addAll(<Interceptor>[
        InterceptorsWrapper(
          onRequest: (options, handler) {
            options.headers['Authorization'] = 'Bearer $token';
            options.headers['Accept-Language'] = language;
            handler.next(options);
          },
        ),
        MeReadCache(now: () => now),
      ]);
  });

  Future<Response<Map<String, dynamic>>> me() =>
      dio.get<Map<String, dynamic>>(MeReadCache.path);

  test('readers that ask together share one read', () async {
    final reads = <Future<Response<Map<String, dynamic>>>>[me(), me(), me()];
    await pumpEventQueue();
    network.answerAll();
    final answers = await Future.wait(reads);

    expect(network.meReads, 1);
    expect(answers.map((r) => r.data!['id']), everyElement('acct-1'));
    // Each reader has its own copy of the body.
    answers.first.data!['id'] = 'changed';
    expect(answers.last.data!['id'], 'acct-1');
  });

  test('an answer is handed out again for a short while, then read', () async {
    final first = me();
    await pumpEventQueue();
    network.answerAll();
    await first;

    now = now.add(const Duration(seconds: 9));
    await me();
    expect(network.meReads, 1);

    now = now.add(const Duration(seconds: 2));
    final late = me();
    await pumpEventQueue();
    network.answerAll();
    await late;
    expect(network.meReads, 2);
  });

  test('a person asking again reads fresh, even right after', () async {
    final first = me();
    await pumpEventQueue();
    network.answerAll();
    await first;

    // A pull to refresh, a "check again" or the app back in the foreground.
    MeReadCache.forgetAnswers();
    final again = me();
    await pumpEventQueue();
    expect(network.meReads, 2);
    network.answerAll();
    await again;

    // The fresh answer is shared again until the next ask.
    await me();
    expect(network.meReads, 2);
  });

  test('another token reads again', () async {
    final first = me();
    await pumpEventQueue();
    network.answerAll();
    await first;

    token = 'two';
    final second = me();
    await pumpEventQueue();
    network.answerAll();
    await second;
    expect(network.meReads, 2);
    expect(network.sent.last.headers['Authorization'], 'Bearer two');
  });

  test('another language reads again', () async {
    final first = me();
    await pumpEventQueue();
    network.answerAll();
    await first;

    language = 'fr';
    final second = me();
    await pumpEventQueue();
    network.answerAll();
    await second;
    expect(network.meReads, 2);
  });

  test('a write drops the kept answer, so the next read is fresh', () async {
    final first = me();
    await pumpEventQueue();
    network.answerAll();
    await first;

    final write = dio.put<void>('/api/v1/me/age', data: <String, String>{});
    await pumpEventQueue();
    network.answerAll(<String, Object?>{});
    await write;

    final after = me();
    await pumpEventQueue();
    network.answerAll();
    await after;
    expect(network.meReads, 2);
  });

  test(
    'a read sent after a write starts is not joined to one before it',
    () async {
      final before = me();
      await pumpEventQueue();
      final write = dio.post<void>(
        '/api/v1/me/roles',
        data: <String, String>{},
      );
      await pumpEventQueue();
      final after = me();
      await pumpEventQueue();
      network.answerAll();
      await Future.wait(<Future<Object?>>[before, write, after]);
      expect(network.meReads, 2);
    },
  );

  test('a refused request drops the kept answer', () async {
    final first = me();
    await pumpEventQueue();
    network.answerAll();
    await first;

    network.status = 403;
    final refused = dio.get<void>('/api/v1/orders');
    await pumpEventQueue();
    network.answerAll(<String, Object?>{'error': 'parent_consent_pending'});
    await expectLater(refused, throwsA(isA<DioException>()));

    network.status = 200;
    final after = me();
    await pumpEventQueue();
    network.answerAll();
    await after;
    expect(network.meReads, 2);
  });

  test('a failed read reaches every joined reader and is not kept', () async {
    network.status = 500;
    final reads = <Future<Response<Map<String, dynamic>>>>[me(), me()];
    await pumpEventQueue();
    network.answerAll(<String, Object?>{'error': 'internal'});
    for (final read in reads) {
      await expectLater(read, throwsA(isA<DioException>()));
    }
    expect(network.meReads, 1);

    network.status = 200;
    final again = me();
    await pumpEventQueue();
    network.answerAll();
    await again;
    expect(network.meReads, 2);
  });
}
