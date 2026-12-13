import 'dart:async';

import 'package:apparule/src/core/async/intent_queue.dart';
import 'package:flutter_test/flutter_test.dart';

/// The send of a [IntentQueue] under test: each call waits for the test to
/// answer it, so the order and number of sends can be read.
class _Wire {
  final List<bool> sent = <bool>[];
  final List<Completer<int>> answers = <Completer<int>>[];

  // ignore: avoid_positional_boolean_parameters, matches IntentQueue.send.
  Future<int> send(String key, bool value) {
    sent.add(value);
    final answer = Completer<int>();
    answers.add(answer);
    return answer.future;
  }
}

void main() {
  late _Wire wire;
  late List<String> events;
  late IntentQueue<bool, int> queue;

  setUp(() {
    wire = _Wire();
    events = <String>[];
    queue = IntentQueue<bool, int>(
      send: wire.send,
      onConfirmed: (key, value, result, {required stale}) =>
          events.add('confirmed:$value:$result:${stale ? 'stale' : 'fresh'}'),
      onRolledBack: (key, confirmed, error) =>
          events.add('rolledBack:$confirmed'),
      onIdle: (key) => events.add('idle'),
    );
  });

  test('a request sends the wanted value, not a toggle', () async {
    final done = queue.request('a', true, confirmed: false);
    await Future<void>.delayed(Duration.zero);
    expect(wire.sent, <bool>[true]);
    wire.answers.single.complete(7);
    await done;
    expect(events, <String>['confirmed:true:7:fresh', 'idle']);
    expect(queue.isBusy('a'), isFalse);
  });

  test('like, unlike, like sends once and settles on like', () async {
    final first = queue.request('a', true, confirmed: false);
    final second = queue.request('a', false, confirmed: false);
    final third = queue.request('a', true, confirmed: false);
    await Future<void>.delayed(Duration.zero);
    expect(wire.sent, <bool>[true], reason: 'one send in flight at a time');
    wire.answers.single.complete(1);
    await Future.wait(<Future<void>>[first, second, third]);
    expect(wire.sent, <bool>[true], reason: 'the last wish is already sent');
    expect(events.last, 'idle');
  });

  test('like then unlike sends like, then unlike, in order', () async {
    final first = queue.request('a', true, confirmed: false);
    final second = queue.request('a', false, confirmed: false);
    await Future<void>.delayed(Duration.zero);
    expect(wire.sent, <bool>[true]);
    wire.answers[0].complete(1);
    await Future<void>.delayed(Duration.zero);
    expect(wire.sent, <bool>[true, false]);
    wire.answers[1].complete(0);
    await Future.wait(<Future<void>>[first, second]);
    expect(events, <String>[
      'confirmed:true:1:stale',
      'confirmed:false:0:fresh',
      'idle',
    ]);
  });

  test('tapping back to the confirmed value sends nothing', () async {
    final done = queue.request('a', false, confirmed: false);
    await done;
    expect(wire.sent, isEmpty);
    expect(events, <String>['idle']);
  });

  test('a failure rolls back to the last confirmed value and throws to the '
      'newest caller only', () async {
    final first = queue.request('a', true, confirmed: false);
    final second = queue.request('a', false, confirmed: false);
    await Future<void>.delayed(Duration.zero);
    wire.answers[0].complete(1);
    await Future<void>.delayed(Duration.zero);
    wire.answers[1].completeError(StateError('offline'));
    await first;
    await expectLater(second, throwsStateError);
    expect(events, contains('rolledBack:true'));
    expect(queue.isBusy('a'), isFalse);
  });

  test('a first send that fails rolls back to the starting value', () async {
    final done = queue.request('a', true, confirmed: false);
    await Future<void>.delayed(Duration.zero);
    wire.answers.single.completeError(StateError('500'));
    await expectLater(done, throwsStateError);
    expect(events, <String>['rolledBack:false', 'idle']);
  });

  test('keys do not wait for each other', () async {
    unawaited(queue.request('a', true, confirmed: false));
    unawaited(queue.request('b', true, confirmed: false));
    await Future<void>.delayed(Duration.zero);
    expect(wire.sent, <bool>[true, true]);
    expect(queue.busyCount, 2);
  });
}
