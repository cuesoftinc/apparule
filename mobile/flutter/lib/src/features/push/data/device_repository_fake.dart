import 'package:apparule/src/features/push/data/device_repository.dart';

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
