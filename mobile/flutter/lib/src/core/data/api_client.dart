import 'package:apparule/src/core/data/parent_consent_refusals.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/data/session_ended.dart';
import 'package:apparule/src/core/telemetry/telemetry_service.dart';
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'api_client.g.dart';

/// The single configured Dio client (mobile-implementation.md §6) — the
/// auth repository and the `*Remote` repositories share it.
///
/// `API_URL` is the origin serving `/api/v1`, injected through
/// `--dart-define-from-file=env/<flavor>.json` (§2). Every request carries
/// `Authorization: Bearer <token>` while a session token is at rest. A 403
/// for an account that waits for its parent's approval is counted in
/// [parentConsentRefusalsProvider], so the app can say why. A 401 that ends
/// the session of the token the request carried clears that token and is
/// counted in [sessionEndedProvider], which signs the app out. A read that
/// fails to connect is sent once more after a short pause: the sockets of an
/// app woken from the background (a tapped push above all) are often dead.
const String _retriedKey = 'connection_retried';
const Duration _retryPause = Duration(milliseconds: 600);

bool _deadConnection(DioException error) =>
    error.requestOptions.method == 'GET' &&
    error.requestOptions.extra[_retriedKey] != true &&
    (error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout);

@Riverpod(keepAlive: true)
Dio apiClient(Ref ref) {
  final persistence = ref.watch(persistenceServiceProvider);
  final dio = Dio(
    BaseOptions(
      // ignore: avoid_redundant_argument_values, unset API_URL is the empty default.
      baseUrl: const String.fromEnvironment('API_URL'),
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
    ),
  );
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await persistence.readSessionToken();
        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
      onError: (error, handler) async {
        if (_deadConnection(error)) {
          error.requestOptions.extra[_retriedKey] = true;
          await Future<void>.delayed(_retryPause);
          try {
            handler.resolve(await dio.fetch<dynamic>(error.requestOptions));
          } on DioException catch (retry) {
            handler.next(retry);
          }
          return;
        }
        final response = error.response;
        if (isParentConsentRefusal(response?.statusCode, response?.data)) {
          ref.read(parentConsentRefusalsProvider.notifier).refused();
        }
        if (isSessionEnded(response?.statusCode, response?.data)) {
          // Only the session the request carried: a late answer to an old
          // token must not sign out a newer sign-in.
          final sent = error.requestOptions.headers['Authorization'];
          final current = await persistence.readSessionToken();
          if (current != null && sent == 'Bearer $current') {
            await persistence.clearSessionToken();
            ref.read(sessionEndedProvider.notifier).ended();
          }
        }
        handler.next(error);
      },
    ),
  );
  ref.read(telemetryServiceProvider).instrumentHttp(dio);
  ref.onDispose(dio.close);
  return dio;
}
