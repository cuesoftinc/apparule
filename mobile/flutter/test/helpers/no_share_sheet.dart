import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';

/// A host with no platform share sheet: the share fails and the app copies
/// the text instead, through a clipboard that takes it. Desktop test hosts
/// register a share of their own, so a test of that fallback says so.
void useNoShareSheet() {
  late SharePlatform original;
  setUp(() {
    original = SharePlatform.instance;
    SharePlatform.instance = _NoShareSheet();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          return null;
        });
  });
  tearDown(() {
    SharePlatform.instance = original;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });
}

class _NoShareSheet extends SharePlatform {
  @override
  Future<ShareResult> share(ShareParams params) =>
      Future<ShareResult>.error(UnsupportedError('no share sheet'));
}
