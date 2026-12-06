import 'package:apparule/src/features/auth/data/app_attest.dart';
import 'package:apparule/src/features/auth/data/app_integrity.dart';
import 'package:apparule/src/features/auth/data/app_integrity_platform.dart';
import 'package:apparule/src/features/auth/data/play_integrity.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

// Which device check each platform runs.

void main() {
  final dio = Dio();

  test('Android runs Play Integrity', () {
    final integrity = platformAppIntegrity(
      dio,
      platform: TargetPlatform.android,
    );
    expect(integrity, isA<PlayIntegrity>());
    expect(integrity.platform, 'android');
  });

  test('iPhone runs App Attest', () {
    final integrity = platformAppIntegrity(dio, platform: TargetPlatform.iOS);
    expect(integrity, isA<AppAttest>());
    expect(integrity.platform, 'ios');
  });

  for (final platform in [
    TargetPlatform.macOS,
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.fuchsia,
  ]) {
    test('${platform.name} sends no proof', () {
      expect(
        platformAppIntegrity(dio, platform: platform),
        isA<NoAppIntegrity>(),
      );
    });
  }
}
