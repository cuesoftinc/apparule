import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:dio/dio.dart';

/// The real notifications repository over `/api/v1`:
///
///   `GET /notifications` (paged by `next_cursor`),
///   `POST /notifications/read` (every notification, or `{ids}`) and
///   `DELETE /notifications/{id}` (a cleared row stays gone after a reload).
///
/// Kinds the app has no row for (account notices) are skipped.
///
/// A store build names its store ([store], `X-Apparule-Store`), so the server
/// words each notice for a build that may not sell promotion.
class NotificationRepositoryApi implements NotificationRepository {
  NotificationRepositoryApi({required this._dio, this.store});

  /// The app store this build was published through; null on a dev build.
  final String? store;

  static const String _path = '/api/v1/notifications';
  static const String _systemActor = 'Apparule';

  final Dio _dio;

  @override
  Future<List<AppNotification>> notifications() async {
    final out = <AppNotification>[];
    String? cursor;
    do {
      final response = await _dio.get<Map<String, dynamic>>(
        _path,
        queryParameters: <String, Object?>{'limit': 100, 'cursor': ?cursor},
        options: store == null
            ? null
            : Options(headers: <String, String>{storeHeader: store!}),
      );
      final page = response.data!;
      for (final item in page['items'] as List<dynamic>? ?? <dynamic>[]) {
        if (_notification(item as Map<String, dynamic>) case final note?) {
          out.add(note);
        }
      }
      cursor = page['next_cursor'] as String?;
    } while (cursor != null);
    return out;
  }

  @override
  Future<void> markAllRead() async {
    await _dio.post<void>('$_path/read', data: <String, Object?>{});
  }

  @override
  Future<void> markOrderKindsRead() async {
    final ids = <String>[
      for (final note in await notifications())
        if (note.unread && note.kind.isOrderKind) note.id,
    ];
    if (ids.isEmpty) return;
    await _dio.post<void>('$_path/read', data: <String, Object?>{'ids': ids});
  }

  @override
  Future<void> remove(String id) async {
    await _dio.delete<void>('$_path/${Uri.encodeComponent(id)}');
  }

  @override
  Future<int> unreadOrderCount() async => (await notifications())
      .where((note) => note.unread && note.kind.isOrderKind)
      .length;

  AppNotification? _notification(Map<String, dynamic> json) {
    final kind = NotificationKind.values
        .where((kind) => kind.wireName == json['kind'])
        .firstOrNull;
    if (kind == null) return null;
    final actor = json['actor'] as Map<String, dynamic>?;
    final readAt = json['read_at'] as String?;
    return AppNotification(
      id: json['id'] as String,
      kind: kind,
      payloadRef: json['payload_ref'] as String? ?? '',
      text: json['text'] as String? ?? '',
      actorUsername: actor?['username'] as String? ?? _systemActor,
      actorAvatarUrl: actor?['avatar_url'] as String?,
      thumbUrl: json['thumb_url'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      readAt: readAt == null ? null : DateTime.parse(readAt),
      params: <String, String>{
        for (final entry
            in (json['params'] as Map<String, dynamic>? ??
                    const <String, dynamic>{})
                .entries)
          if (entry.value is String) entry.key: entry.value as String,
      },
    );
  }
}
