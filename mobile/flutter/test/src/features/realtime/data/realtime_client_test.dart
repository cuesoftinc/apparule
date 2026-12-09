import 'dart:async';
import 'dart:convert';

import 'package:apparule/src/features/realtime/data/realtime_client.dart';
import 'package:dio/dio.dart';
// flutter_test already depends on it; the tests drive the client's timers.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSocket implements RealtimeSocket {
  final StreamController<Object?> _in = StreamController<Object?>();
  final List<String> sent = <String>[];
  bool closed = false;

  @override
  Stream<Object?> get messages => _in.stream;

  @override
  bool get isOpen => !closed;

  @override
  void send(String data) => sent.add(data);

  @override
  Future<void> close() async {
    closed = true;
    await _in.close();
  }

  void say(Map<String, Object?> frame) => _in.add(jsonEncode(frame));
  void drop() => unawaited(_in.close());
}

RealtimeClientSocket _client(
  List<_FakeSocket> sockets, {
  List<String>? urls,
  Future<({String url, String ticket})> Function()? ticket,
}) => RealtimeClientSocket(
  ticket:
      ticket ?? () async => (url: 'wss://rt.test/v1/socket', ticket: 'ws1.a.b'),
  open: (url) async {
    urls?.add(url);
    final s = _FakeSocket();
    sockets.add(s);
    return s;
  },
  random: () => 0,
);

void main() {
  test('opens with the ticket once a screen attaches and reports it', () {
    fakeAsync((async) {
      final sockets = <_FakeSocket>[];
      final urls = <String>[];
      final c = _client(sockets, urls: urls);
      final changes = <bool>[];
      c.status.listen(changes.add);
      c.attach();
      async.flushMicrotasks();
      expect(urls, <String>['wss://rt.test/v1/socket?ticket=ws1.a.b']);
      expect(c.connected, isTrue);
      expect(changes, <bool>[true]);
    });
  });

  test('delivers frames, ignores junk, and sends only while open', () {
    fakeAsync((async) {
      final sockets = <_FakeSocket>[];
      final c = _client(sockets);
      final got = <RealtimeFrame>[];
      c.frames.listen(got.add);
      expect(c.send(<String, Object?>{'t': 'typing'}), isFalse);
      c.attach();
      async.flushMicrotasks();
      sockets.single
        ..say(<String, Object?>{
          't': 'inbox.updated',
          'conversation_id': 'c1',
        })
        .._in.add('not json')
        .._in.add(jsonEncode(<String, Object?>{'x': 1}));
      async.flushMicrotasks();
      expect(got.map((f) => f.type), <String>['inbox.updated']);
      expect(got.single.conversationId, 'c1');
      expect(c.send(<String, Object?>{'t': 'typing'}), isTrue);
      expect(sockets.single.sent, hasLength(1));
    });
  });

  test('reconnects with a new ticket after a goodbye and rejoins rooms', () {
    fakeAsync((async) {
      final sockets = <_FakeSocket>[];
      final c = _client(sockets)..attach();
      final leave = c.joinRoom('live-1');
      async.flushMicrotasks();
      expect(
        sockets.single.sent,
        contains(
          jsonEncode(<String, Object?>{
            't': 'subscribe',
            'live_id': 'live-1',
          }),
        ),
      );
      sockets.single.say(<String, Object?>{
        't': 'goodbye',
        'reason': 'ticket_expired',
      });
      async.flushMicrotasks();
      expect(c.connected, isFalse);
      async.elapse(const Duration(seconds: 1));
      expect(sockets, hasLength(2));
      expect(
        sockets.last.sent,
        contains(
          jsonEncode(<String, Object?>{
            't': 'subscribe',
            'live_id': 'live-1',
          }),
        ),
      );
      leave();
      expect(sockets.last.sent.last, contains('unsubscribe'));
    });
  });

  test('backs off after a drop and waits five minutes with no gateway', () {
    fakeAsync((async) {
      final sockets = <_FakeSocket>[];
      _client(sockets).attach();
      async.flushMicrotasks();
      sockets.single.drop();
      async
        ..flushMicrotasks()
        ..elapse(const Duration(milliseconds: 499));
      expect(sockets, hasLength(1));
      async.elapse(const Duration(milliseconds: 1));
      expect(sockets, hasLength(2));

      var asked = 0;
      final none = _client(
        <_FakeSocket>[],
        ticket: () async {
          asked++;
          throw DioException(
            requestOptions: RequestOptions(),
            response: Response<Object?>(
              requestOptions: RequestOptions(),
              statusCode: 503,
            ),
          );
        },
      )..attach();
      async
        ..flushMicrotasks()
        ..elapse(const Duration(minutes: 4));
      expect(asked, 1);
      async.elapse(const Duration(minutes: 1));
      expect(asked, 2);
      expect(none.connected, isFalse);
    });
  });

  test('the last screen to leave closes the socket after a moment', () {
    fakeAsync((async) {
      final sockets = <_FakeSocket>[];
      final c = _client(sockets);
      final leave = c.attach();
      async.flushMicrotasks();
      leave();
      expect(c.connected, isTrue);
      async.elapse(RealtimeClientSocket.idleClose);
      expect(c.connected, isFalse);
      expect(sockets.single.closed, isTrue);
    });
  });

  test('a link polls while the socket is down and slows while it is up', () {
    fakeAsync((async) {
      final sockets = <_FakeSocket>[];
      var tickets = 0;
      final c = _client(
        sockets,
        ticket: () async {
          // The first ticket works; once it drops there is no gateway.
          if (++tickets > 1) {
            throw DioException(
              requestOptions: RequestOptions(),
              response: Response<Object?>(
                requestOptions: RequestOptions(),
                statusCode: 503,
              ),
            );
          }
          return (url: 'wss://rt.test/v1/socket', ticket: 'ws1.a.b');
        },
      );
      var polls = 0;
      final link = RealtimeLink(
        client: c,
        onFrame: (_) {},
        onPoll: () => polls++,
        pollEvery: const Duration(seconds: 5),
      )..start();
      // Up as soon as the ticket answers: only the slow safety read runs.
      async.elapse(const Duration(seconds: 30));
      expect(c.connected, isTrue);
      expect(polls, 0);
      // Down: the fast timer takes over.
      sockets.single.drop();
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 5));
      expect(polls, 1);
      link.dispose();
    });
  });

  test('the idle client never polls', () {
    fakeAsync((async) {
      var polls = 0;
      final link = RealtimeLink(
        client: RealtimeClientIdle(),
        onFrame: (_) {},
        onPoll: () => polls++,
        pollEvery: const Duration(seconds: 5),
      )..start();
      async.elapse(const Duration(minutes: 1));
      expect(polls, 0);
      link.dispose();
    });
  });
}
