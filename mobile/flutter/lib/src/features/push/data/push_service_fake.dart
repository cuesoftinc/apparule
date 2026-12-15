import 'dart:async';

import 'package:apparule/src/features/push/data/push_service.dart';

/// Dev and CI push: grants permission, serves one fixed token and lets a test
/// or a dev phone play messages in with [tap], [arrive] and [rotateToken].
class PushServiceFake implements PushService {
  PushServiceFake({this.granted = true, this.initial});

  /// Whether the permission prompt is answered yes.
  bool granted;

  /// The notification that "started the app", served once.
  PushMessage? initial;

  /// The token this device holds.
  String currentToken = 'fake-device-token';

  /// How many times permission was asked.
  int permissionAsks = 0;

  /// How many times the token was dropped.
  int forgotten = 0;

  final StreamController<String> _tokens = StreamController<String>.broadcast();
  final StreamController<PushMessage> _opened =
      StreamController<PushMessage>.broadcast();
  final StreamController<PushMessage> _received =
      StreamController<PushMessage>.broadcast();

  @override
  bool get isAvailable => true;

  @override
  Future<bool> permissionGranted() async => granted && permissionAsks > 0;

  @override
  Future<bool> requestPermission() async {
    permissionAsks++;
    return granted;
  }

  @override
  Future<String?> token() async => granted ? currentToken : null;

  @override
  Stream<String> get tokenRefreshes => _tokens.stream;

  @override
  Stream<PushMessage> get opened => _opened.stream;

  @override
  Stream<PushMessage> get received => _received.stream;

  @override
  Future<PushMessage?> initialMessage() async {
    final message = initial;
    initial = null;
    return message;
  }

  @override
  Future<void> forgetToken() async => forgotten++;

  /// A person tapped a notification.
  void tap(Map<String, String> data) => _opened.add(PushMessage(data));

  /// A message arrived with the app open.
  void arrive(Map<String, String> data) => _received.add(PushMessage(data));

  /// The platform rotated the token.
  void rotateToken(String token) {
    currentToken = token;
    _tokens.add(token);
  }
}
