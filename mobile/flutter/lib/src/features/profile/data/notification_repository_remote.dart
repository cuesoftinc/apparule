import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:dio/dio.dart';

/// Real API implementation of [NotificationRepository]
/// (mobile-implementation.md §1 phase 4; api.md §2.4 Notifications; SOC-008).
///
/// Fronts:
/// - Activity list (`GET /api/v1/notifications`)
/// - Mark all / order-kind read (`POST /api/v1/notifications/read`)
/// - Swipe-to-clear / dismiss (`DELETE /api/v1/notifications/:id`)
/// - Orders-tab badge sync (MI-16)
class NotificationRepositoryRemote implements NotificationRepository {
  NotificationRepositoryRemote({
    required this.dio,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Dio dio;
  final DateTime Function() _now;

  final List<AppNotification> _cachedNotifications = <AppNotification>[];
  final Set<String> _dismissedIds = <String>{};
  bool _hasLoaded = false;

  @override
  Future<List<AppNotification>> notifications() async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/notifications',
    );
    final data = response.data;
    final rawItems = switch (data?['items']) {
      final List<dynamic> list => list,
      _ => const <dynamic>[],
    };

    _cachedNotifications.clear();
    for (final raw in rawItems) {
      if (raw is! Map<String, dynamic>) continue;
      final id = raw['id'] as String? ?? '';
      if (_dismissedIds.contains(id)) continue;
      _cachedNotifications.add(_parseNotification(raw));
    }

    _cachedNotifications.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _hasLoaded = true;
    return List<AppNotification>.unmodifiable(_cachedNotifications);
  }

  @override
  Future<void> markAllRead() async {
    await dio.post<void>(
      '/api/v1/notifications/read',
      data: <String, dynamic>{},
    );
    final now = _now();
    for (var i = 0; i < _cachedNotifications.length; i++) {
      if (_cachedNotifications[i].unread) {
        _cachedNotifications[i] = _cachedNotifications[i].copyWith(
          readAt: now,
        );
      }
    }
  }

  @override
  Future<void> markOrderKindsRead() async {
    if (!_hasLoaded) {
      await notifications();
    }
    final unreadOrderIds = <String>[];
    for (final n in _cachedNotifications) {
      if (n.unread && n.kind.isOrderKind) {
        unreadOrderIds.add(n.id);
      }
    }

    if (unreadOrderIds.isNotEmpty) {
      await dio.post<void>(
        '/api/v1/notifications/read',
        data: <String, dynamic>{'ids': unreadOrderIds},
      );
      final now = _now();
      for (var i = 0; i < _cachedNotifications.length; i++) {
        final n = _cachedNotifications[i];
        if (n.unread && n.kind.isOrderKind) {
          _cachedNotifications[i] = n.copyWith(readAt: now);
        }
      }
    }
  }

  @override
  Future<void> remove(String id) async {
    _dismissedIds.add(id);
    _cachedNotifications.removeWhere((n) => n.id == id);
    try {
      await dio.delete<void>('/api/v1/notifications/$id');
    } on DioException {
      // Server may prune by retention without exposing a delete route.
    }
  }

  @override
  Future<int> unreadOrderCount() async {
    if (!_hasLoaded) {
      await notifications();
    }
    return _cachedNotifications
        .where((n) => n.unread && n.kind.isOrderKind)
        .length;
  }

  AppNotification _parseNotification(Map<String, dynamic> json) {
    final actor = json['actor'] as Map<String, dynamic>?;
    final readAtRaw = json['read_at'];
    return AppNotification(
      id: json['id'] as String? ?? '',
      kind: NotificationKind.fromWireName(json['kind'] as String),
      payloadRef: json['payload_ref'] as String? ?? '',
      text: json['text'] as String? ?? '',
      actorUsername: actor?['username'] as String? ?? '',
      actorAvatarUrl: actor?['avatar_url'] as String?,
      thumbUrl: json['thumb_url'] as String?,
      readAt: switch (readAtRaw) {
        final String s => DateTime.tryParse(s),
        _ => null,
      },
      createdAt: switch (json['created_at']) {
        final String s => DateTime.tryParse(s) ?? _now(),
        _ => _now(),
      },
    );
  }
}
