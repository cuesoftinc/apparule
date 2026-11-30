import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/earnings/domain/earnings_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:apparule/src/routing/router.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'api_client.g.dart';

/// The single configured Dio client (mobile-implementation.md §6) — the
/// auth repository and the `*Remote` repositories share it.
///
/// `API_URL` is the origin serving `/api/v1`, injected through
/// `--dart-define-from-file=env/<flavor>.json` (§2). Every request carries
/// `Authorization: Bearer <token>` while a session token is at rest.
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
    ApparuleApiInterceptor(
      persistence: persistence,
      onUnauthorized: () {
        try {
          ref.read(routerProvider).go(const SignInRoute().location);
        } on Object {
          // In test environments without routerProvider.
        }
      },
    ),
  );
  ref.onDispose(dio.close);
  return dio;
}

/// Generic ecosystem API error envelope representation (api.md §3).
class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
    this.details,
  });

  final String code;
  final String message;
  final int? statusCode;
  final Map<String, dynamic>? details;

  @override
  String toString() =>
      'ApiException($code, statusCode: $statusCode: $message)';
}

/// Maps an ecosystem error envelope `{"error": {code, message, details}}`
/// to the corresponding feature's typed domain exception.
Exception mapApiError({
  required int? statusCode,
  required String code,
  required String message,
  Map<String, dynamic>? details,
}) {
  // 1. Capture QC errors (capture-qc.md §1–2, flows/vault.md §1).
  const qcCodes = <String>{
    'undecodable_image',
    'low_resolution',
    'poor_lighting',
    'blurry',
    'no_body',
    'multiple_bodies',
    'partial_body',
    'not_frontal',
    'not_side_profile',
    'camera_tilt',
    'arms_position',
    'too_far',
    'file_too_large',
    'unsupported_type',
  };
  final rawPose = details?['pose'] as String? ??
      (details?['qc'] is Map
          ? (details!['qc'] as Map)['pose'] as String?
          : null);

  if (qcCodes.contains(code) || rawPose != null) {
    final pose = rawPose != null
        ? CapturePose.fromWireName(rawPose)
        : (code == 'not_side_profile'
            ? CapturePose.side
            : CapturePose.front);
    return CaptureQcException(code, pose: pose);
  }

  // 2. Orders errors (flows/request.md §1).
  switch (code) {
    case 'duplicate_request':
      return OrderException(OrderErrorCode.duplicateRequest, message);
    case 'snapshot_invalid':
      return OrderException(OrderErrorCode.snapshotInvalid, message);
    case 'network_failed':
      return OrderException(OrderErrorCode.networkFailed, message);
  }

  // 3. Earnings errors (flows/designer.md §1).
  switch (code) {
    case 'designer_profile_required':
      return EarningsException(
        EarningsErrorCode.designerProfileRequired,
        message,
      );
    case 'bank_resolution_failed':
      return EarningsException(
        EarningsErrorCode.bankResolutionFailed,
        message,
      );
    case 'validation_failed':
      return EarningsException(
        EarningsErrorCode.validationFailed,
        message,
      );
  }

  // 4. Auth errors (flows/auth.md §4).
  switch (code) {
    case 'account_disabled':
    case 'user_disabled':
      return AuthException(AuthErrorCode.userDisabled, message);
    case 'canceled':
      return AuthException(AuthErrorCode.canceled, message);
    case 'network':
      return AuthException(AuthErrorCode.network, message);
  }

  // 5. Default generic API exception.
  return ApiException(
    code: code,
    message: message,
    statusCode: statusCode,
    details: details,
  );
}

/// The Dio interceptor that injects auth tokens, handles 401 token invalidation
/// with C1 routing, and unpacks the `{"error": {code, message, details}}`
/// envelope into each feature's typed domain exception.
class ApparuleApiInterceptor extends Interceptor {
  ApparuleApiInterceptor({
    required this.persistence,
    this.onUnauthorized,
  });

  final PersistenceService persistence;
  final void Function()? onUnauthorized;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final token = await persistence.readSessionToken();
    if (token != null && token.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final statusCode = err.response?.statusCode;

    // 401 handling: clears the stored token and triggers C1 route.
    if (statusCode == 401) {
      await persistence.clearSessionToken();
      onUnauthorized?.call();
    }

    // Envelope parsing: {"error": {"code", "message", "details"}}
    final responseData = err.response?.data;
    if (responseData is Map) {
      final errorData = responseData['error'];
      if (errorData is Map) {
        final code = errorData['code'];
        final message = errorData['message'];
        final details = errorData['details'];

        if (code is String) {
          final typedException = mapApiError(
            statusCode: statusCode,
            code: code,
            message: message is String ? message : code,
            details: details is Map<String, dynamic>
                ? details
                : (details is Map
                    ? Map<String, dynamic>.from(details)
                    : null),
          );

          return handler.reject(
            err.copyWith(
              error: typedException,
              message: message is String ? message : err.message,
            ),
          );
        }
      }
    }

    // Transport / connection failure mapping
    if (err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.sendTimeout ||
        err.type == DioExceptionType.receiveTimeout ||
        err.type == DioExceptionType.connectionError) {
      return handler.reject(
        err.copyWith(
          error: AuthException(AuthErrorCode.network, err.message),
        ),
      );
    }

    handler.next(err);
  }
}

/// A cursor-paginated page of items (api.md §3: `?cursor=` + `limit`).
class Page<T> {
  const Page({
    required this.items,
    this.nextCursor,
  });

  /// Unpacks `{items: [...], next_cursor: "..."}` with [itemFromJson].
  factory Page.fromJson(
    Map<String, dynamic> json,
    T Function(dynamic item) itemFromJson,
  ) {
    final rawItems = json['items'];
    final items = <T>[
      if (rawItems is List)
        for (final item in rawItems) itemFromJson(item),
    ];
    final nextCursor = json['next_cursor'] as String?;
    return Page(items: items, nextCursor: nextCursor);
  }

  /// The page's items.
  final List<T> items;

  /// The cursor for the next page, or null when this is the final page.
  final String? nextCursor;

  /// Whether another page of items is available.
  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;
}

/// Follows `next_cursor` until null or [maxPages] is reached, collecting
/// all items into a single list.
Future<List<T>> fetchAllPages<T>({
  required Future<Page<T>> Function(String? cursor) fetchPage,
  int? maxPages,
}) async {
  final allItems = <T>[];
  String? cursor;
  var count = 0;
  do {
    final page = await fetchPage(cursor);
    allItems.addAll(page.items);
    cursor = page.nextCursor;
    count++;
    if (maxPages != null && count >= maxPages) break;
  } while (cursor != null && cursor.isNotEmpty);
  return allItems;
}

/// Yields sequential [Page]s by following each page's `next_cursor`.
Stream<Page<T>> followPages<T>({
  required Future<Page<T>> Function(String? cursor) fetchPage,
  int? maxPages,
}) async* {
  String? cursor;
  var count = 0;
  do {
    final page = await fetchPage(cursor);
    yield page;
    cursor = page.nextCursor;
    count++;
    if (maxPages != null && count >= maxPages) break;
  } while (cursor != null && cursor.isNotEmpty);
}

/// Convenience GET for a cursor-paginated endpoint returning
/// `{items, next_cursor}`.
Future<Page<T>> fetchApiPage<T>(
  Dio dio,
  String path, {
  required T Function(dynamic json) itemFromJson,
  String? cursor,
  int? limit,
  Map<String, dynamic>? queryParameters,
}) async {
  final query = <String, dynamic>{
    ...?queryParameters,
    if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    'limit': ?limit,
  };
  final response = await dio.get<Map<String, dynamic>>(
    path,
    queryParameters: query,
  );
  return Page<T>.fromJson(
    response.data ?? const <String, dynamic>{},
    itemFromJson,
  );
}

extension DioExceptionX on DioException {
  /// Unwraps the typed domain exception attached by [ApparuleApiInterceptor],
  /// or returns this if no typed exception is present.
  Exception get typedError {
    final err = error;
    return err is Exception ? err : this;
  }
}
