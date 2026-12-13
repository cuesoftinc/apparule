import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:dio/dio.dart';

/// The real roles over `/api/v1`: `GET /me` for the set, `PUT` and `DELETE
/// /me/roles/{role}` to switch one.
class RolesRepositoryApi implements RolesRepository {
  RolesRepositoryApi({required this._dio});

  final Dio _dio;

  @override
  Future<Set<String>> roles() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/me');
    return rolesFromJson(response.data);
  });

  @override
  Future<Set<String>> enable(String role) => mapApiErrors(() async {
    final response = await _dio.put<Object?>('/api/v1/me/roles/$role');
    final body = response.data;
    return body is Map<String, dynamic> && body['roles'] is List<dynamic>
        ? rolesFromJson(body)
        : await _read();
  });

  @override
  Future<Set<String>> disable(String role) => mapApiErrors(() async {
    final response = await _dio.delete<Object?>('/api/v1/me/roles/$role');
    final body = response.data;
    return body is Map<String, dynamic> && body['roles'] is List<dynamic>
        ? rolesFromJson(body)
        : await _read();
  });

  Future<Set<String>> _read() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/me');
    return rolesFromJson(response.data);
  }
}

/// The `roles` list of a `/me` or role-switch payload as a set; none reads
/// as empty.
Set<String> rolesFromJson(Map<String, dynamic>? json) => <String>{
  if (json?['roles'] case final List<dynamic> list)
    for (final role in list)
      if (role is String) role,
};
