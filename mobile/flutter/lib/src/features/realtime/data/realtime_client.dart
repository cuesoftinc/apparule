import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One frame from api/realtime (api.md §2.5). Every frame is a pointer: ids,
/// a status or a count, never a message body; a screen fetches the body over
/// REST.
class RealtimeFrame {
  const RealtimeFrame(this.type, this.json);

  /// The frame's `t`: `inbox.updated`, `typing`, `live.state`,
  /// `live.comments`, `live.hearts`, `live.look`, `subscribed` (a room is
  /// listening: reread what was missed; `goodbye` is handled by the
  /// client itself).
  final String type;
  final Map<String, Object?> json;

  String? get conversationId => json['conversation_id'] as String?;
  String? get accountId => json['account_id'] as String?;
  String? get liveId => json['live_id'] as String?;

  static RealtimeFrame? parse(Object? data) {
    if (data is! String) return null;
    try {
      final decoded = jsonDecode(data);
      if (decoded is! Map<String, Object?>) return null;
      final t = decoded['t'];
      return t is String ? RealtimeFrame(t, decoded) : null;
    } on FormatException {
      return null;
    }
  }
}

/// What the client needs of a socket, so a test can stand one in.
abstract class RealtimeSocket {
  Stream<Object?> get messages;
  bool get isOpen;
  void send(String data);
  Future<void> close();
}

typedef SocketOpener = Future<RealtimeSocket> Function(String url);

class _IoSocket implements RealtimeSocket {
  _IoSocket(this._ws);
  final WebSocket _ws;

  @override
  Stream<Object?> get messages => _ws;

  @override
  bool get isOpen => _ws.readyState == WebSocket.open;

  @override
  void send(String data) => _ws.add(data);

  @override
  Future<void> close() => _ws.close();
}

Future<RealtimeSocket> _openIo(String url) async => _IoSocket(
  await WebSocket.connect(url).timeout(const Duration(seconds: 10)),
);

/// The socket of api/realtime, shared by every screen. While it is down
/// [connected] is false and each screen polls as it always did.
abstract class RealtimeClient {
  Stream<RealtimeFrame> get frames;

  /// Emits each change of [connected].
  Stream<bool> get status;
  bool get connected;

  /// A screen starts listening; the first one opens the socket and the last
  /// one to leave closes it a moment later. Call the result to leave.
  void Function() attach();

  /// Sends a client frame; false when the socket is not open.
  bool send(Map<String, Object?> frame);

  /// Joins a live room (counted: two screens on one room share it).
  void Function() joinRoom(String liveId);
}

/// No socket at all: the fakes, and any build without the service.
class RealtimeClientIdle implements RealtimeClient {
  @override
  Stream<RealtimeFrame> get frames => const Stream<RealtimeFrame>.empty();

  @override
  Stream<bool> get status => const Stream<bool>.empty();

  @override
  bool get connected => false;

  @override
  void Function() attach() => () {};

  @override
  bool send(Map<String, Object?> frame) => false;

  @override
  void Function() joinRoom(String liveId) => () {};
}

/// The ticket call: `POST /api/v1/realtime/ticket` → `{url, ticket}`.
typedef TicketFetcher = Future<({String url, String ticket})> Function();

Future<({String url, String ticket})> Function() dioTicket(Dio dio) =>
    () async {
      final res = await dio.post<Map<String, Object?>>(
        '/api/v1/realtime/ticket',
      );
      final body = res.data ?? const <String, Object?>{};
      return (
        url: body['url']! as String,
        ticket: body['ticket']! as String,
      );
    };

class RealtimeClientSocket implements RealtimeClient {
  RealtimeClientSocket({
    required this._ticket,
    this._open = _openIo,
    double Function()? random,
  }) : _random = random ?? Random().nextDouble;

  static const Duration minDelay = Duration(seconds: 1);
  static const Duration maxDelay = Duration(seconds: 60);

  /// No gateway, or too many tickets: ask again only after this.
  static const Duration unavailableDelay = Duration(minutes: 5);
  static const Duration idleClose = Duration(seconds: 5);

  final TicketFetcher _ticket;
  final SocketOpener _open;
  final double Function() _random;
  final StreamController<RealtimeFrame> _frames =
      StreamController<RealtimeFrame>.broadcast();
  final StreamController<bool> _status = StreamController<bool>.broadcast();
  final Map<String, int> _rooms = <String, int>{};

  RealtimeSocket? _socket;
  StreamSubscription<Object?>? _sub;
  Timer? _retry;
  Timer? _idle;
  int _listeners = 0;
  int _attempt = 0;
  bool _connecting = false;
  bool _stopped = true;
  bool _connected = false;

  @override
  Stream<RealtimeFrame> get frames => _frames.stream;

  @override
  Stream<bool> get status => _status.stream;

  @override
  bool get connected => _connected;

  @override
  void Function() attach() {
    _listeners++;
    _idle?.cancel();
    _idle = null;
    if (_stopped) {
      _stopped = false;
      _attempt = 0;
      unawaited(_connect());
    }
    var left = false;
    return () {
      if (left) return;
      left = true;
      _listeners--;
      if (_listeners <= 0) {
        _idle ??= Timer(idleClose, _stop);
      }
    };
  }

  void _stop() {
    _idle = null;
    if (_listeners > 0) return;
    _stopped = true;
    _retry?.cancel();
    _retry = null;
    final socket = _socket;
    _socket = null;
    unawaited(_sub?.cancel());
    _sub = null;
    if (socket != null) unawaited(socket.close());
    _setConnected(false);
  }

  @override
  bool send(Map<String, Object?> frame) {
    final socket = _socket;
    if (socket == null || !socket.isOpen) return false;
    socket.send(jsonEncode(frame));
    return true;
  }

  @override
  void Function() joinRoom(String liveId) {
    final n = (_rooms[liveId] ?? 0) + 1;
    _rooms[liveId] = n;
    if (n == 1) send(<String, Object?>{'t': 'subscribe', 'live_id': liveId});
    var left = false;
    return () {
      if (left) return;
      left = true;
      final rest = (_rooms[liveId] ?? 1) - 1;
      if (rest <= 0) {
        _rooms.remove(liveId);
        send(<String, Object?>{'t': 'unsubscribe', 'live_id': liveId});
      } else {
        _rooms[liveId] = rest;
      }
    };
  }

  void _setConnected(bool value) {
    if (_connected == value) return;
    _connected = value;
    _status.add(value);
  }

  void _schedule(Duration delay) {
    if (_stopped) return;
    _retry?.cancel();
    _retry = Timer(delay, () => unawaited(_connect()));
  }

  Duration _backoff() {
    final base = min(
      maxDelay.inMilliseconds,
      minDelay.inMilliseconds * pow(2, _attempt).toInt(),
    );
    _attempt++;
    return Duration(
      milliseconds: (base / 2 + _random() * (base / 2)).round(),
    );
  }

  Future<void> _connect() async {
    if (_stopped || _connecting || _socket != null) return;
    _connecting = true;
    ({String url, String ticket}) ticket;
    try {
      ticket = await _ticket();
    } on DioException catch (error) {
      _connecting = false;
      final status = error.response?.statusCode ?? 0;
      _schedule(
        const <int>{401, 404, 429, 503}.contains(status)
            ? unavailableDelay
            : _backoff(),
      );
      return;
    } on Object {
      _connecting = false;
      _schedule(_backoff());
      return;
    }
    _connecting = false;
    if (_stopped) return;
    RealtimeSocket socket;
    try {
      socket = await _open(
        '${ticket.url}?ticket=${Uri.encodeQueryComponent(ticket.ticket)}',
      );
    } on Object {
      _schedule(_backoff());
      return;
    }
    if (_stopped) {
      unawaited(socket.close());
      return;
    }
    _socket = socket;
    _attempt = 0;
    for (final live in _rooms.keys) {
      send(<String, Object?>{'t': 'subscribe', 'live_id': live});
    }
    _setConnected(true);
    _sub = socket.messages.listen(
      (data) {
        final frame = RealtimeFrame.parse(data);
        if (frame == null) return;
        if (frame.type == 'goodbye') {
          // Done with this socket: reconnect with a new ticket.
          unawaited(socket.close());
          return;
        }
        _frames.add(frame);
      },
      onDone: () => _closed(socket),
      onError: (Object _) => _closed(socket),
      cancelOnError: true,
    );
  }

  void _closed(RealtimeSocket socket) {
    if (_socket != socket) return;
    _socket = null;
    _sub = null;
    _setConnected(false);
    _schedule(_backoff());
  }
}

/// The client every screen shares. It is idle (no socket) unless an
/// entrypoint overrides it with the real one (di.dart), so the fakes and the
/// tests never open a connection.
final Provider<RealtimeClient> realtimeClientProvider =
    Provider<RealtimeClient>((ref) => RealtimeClientIdle());

/// A screen's tie to the socket: [onFrame] for each frame, and [onPoll] on a
/// timer that runs at [pollEvery] while the socket is down and at the slow
/// [safetyEvery] while it is up, in case a ping was lost.
class RealtimeLink {
  RealtimeLink({
    required this.client,
    required this.onFrame,
    required this.onPoll,
    required this.pollEvery,
    this.safetyEvery = const Duration(seconds: 60),
  });

  final RealtimeClient client;
  final void Function(RealtimeFrame frame) onFrame;
  final void Function() onPoll;

  /// Zero turns polling off.
  final Duration pollEvery;
  final Duration safetyEvery;

  void Function()? _detach;
  StreamSubscription<RealtimeFrame>? _frames;
  StreamSubscription<bool>? _status;
  Timer? _timer;
  bool _paused = false;

  void start() {
    _detach = client.attach();
    _frames = client.frames.listen(onFrame);
    _status = client.status.listen((_) => _arm());
    _arm();
  }

  /// Stops the timer (a room that ended); frames still arrive until [dispose].
  void pausePolling() {
    _paused = true;
    _timer?.cancel();
    _timer = null;
  }

  void _arm() {
    _timer?.cancel();
    _timer = null;
    // The fakes have no service to wait for, so they poll nothing.
    if (_paused || pollEvery <= Duration.zero || client is RealtimeClientIdle) {
      return;
    }
    final every = client.connected
        ? (pollEvery > safetyEvery ? pollEvery : safetyEvery)
        : pollEvery;
    _timer = Timer.periodic(every, (_) => onPoll());
  }

  void dispose() {
    _timer?.cancel();
    unawaited(_frames?.cancel());
    unawaited(_status?.cancel());
    _detach?.call();
  }
}
