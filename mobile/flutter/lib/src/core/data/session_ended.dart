import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Counts the sessions the API ended under a signed-in user (a `401` with
/// `token_expired` or `unauthenticated`), so the app signs out and the router
/// returns to the sign-in screen (C1) wherever the request was made.
final NotifierProvider<SessionEnded, int> sessionEndedProvider =
    NotifierProvider<SessionEnded, int>(SessionEnded.new);

class SessionEnded extends Notifier<int> {
  @override
  int build() => 0;

  void ended() => state++;
}

/// The API's `error.code` values for a session it no longer accepts.
const Set<String> sessionEndedCodes = <String>{
  'token_expired',
  'unauthenticated',
};

/// Whether [status] and [body] are the API ending the caller's session.
bool isSessionEnded(int? status, Object? body) {
  if (status != 401 || body is! Map || body['error'] is! Map) return false;
  return sessionEndedCodes.contains((body['error'] as Map)['code']);
}
