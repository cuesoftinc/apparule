import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// This phone's push token on the account (`POST` and `DELETE /me/devices`,
/// api.md §2.8). The token goes in the body, never the path.
abstract class DeviceRepository {
  /// Registers [token] for the signed-in account; [platform] is `ios` or
  /// `android`.
  Future<void> register(String token, {required String platform});

  /// Forgets [token] for the signed-in account.
  Future<void> unregister(String token);
}

class DeviceRepositoryApi implements DeviceRepository {
  const DeviceRepositoryApi({required Dio dio}) : _dio = dio;

  static const String _path = '/api/v1/me/devices';

  final Dio _dio;

  @override
  Future<void> register(String token, {required String platform}) async {
    await _dio.post<void>(
      _path,
      data: <String, Object?>{'token': token, 'platform': platform},
    );
  }

  @override
  Future<void> unregister(String token) async {
    await _dio.delete<void>(_path, data: <String, Object?>{'token': token});
  }
}

/// Dev and CI: remembers the tokens it was given.
class DeviceRepositoryFake implements DeviceRepository {
  /// Token to platform, as registered.
  final Map<String, String> registered = <String, String>{};

  @override
  Future<void> register(String token, {required String platform}) async {
    registered[token] = platform;
  }

  @override
  Future<void> unregister(String token) async {
    registered.remove(token);
  }
}

final Provider<DeviceRepository> deviceRepositoryProvider =
    Provider<DeviceRepository>((ref) => DeviceRepositoryFake());
