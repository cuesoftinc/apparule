import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Who the signed-in account is (`GET /me`), read once per repository set:
/// the social payloads mark "mine" by account id and username.
class ApiViewer {
  ApiViewer(this._dio);

  final Dio _dio;
  Future<AccountRef>? _me;

  Future<AccountRef> me() => _me ??= _load();

  Future<AccountRef> _load() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>('/api/v1/me');
      final json = response.data!;
      return AccountRef(
        id: json['id'] as String,
        username: json['username'] as String,
        displayName:
            json['display_name'] as String? ?? json['username'] as String,
        avatarUrl: json['avatar_url'] as String?,
        isDesigner:
            (json['designer'] is Map) &&
            ((json['designer'] as Map)['enabled'] as bool? ?? false),
      );
    } on Object {
      _me = null;
      rethrow;
    }
  }
}

/// The signed-in account, shared by the social API repositories.
final Provider<ApiViewer> apiViewerProvider = Provider<ApiViewer>(
  (ref) => ApiViewer(ref.watch(apiClientProvider)),
);
