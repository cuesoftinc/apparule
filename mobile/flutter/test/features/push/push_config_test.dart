import 'package:apparule/src/features/push/data/push_config.dart';
import 'package:flutter_test/flutter_test.dart';

/// Each platform registers with its own Firebase app's key: an iOS build never
/// sends the Android key, whose app restriction would refuse it.
void main() {
  const full = PushConfig(
    apiKey: 'android-key',
    iosApiKey: 'ios-key',
    projectId: 'p',
    senderId: '1',
    iosAppId: '1:1:ios:a',
    androidAppId: '1:1:android:a',
  );

  test('each platform takes its own key', () {
    expect(full.apiKeyFor(ios: true), 'ios-key');
    expect(full.apiKeyFor(ios: false), 'android-key');
  });

  test('iOS push is off without the iOS key, never falling back', () {
    const noIosKey = PushConfig(
      apiKey: 'android-key',
      projectId: 'p',
      senderId: '1',
      iosAppId: '1:1:ios:a',
      androidAppId: '1:1:android:a',
    );
    expect(noIosKey.isCompleteFor(ios: true), isFalse);
    expect(noIosKey.apiKeyFor(ios: true), isEmpty);
    expect(noIosKey.isCompleteFor(ios: false), isTrue);
  });

  test('a complete config is complete on both platforms', () {
    expect(full.isCompleteFor(ios: true), isTrue);
    expect(full.isCompleteFor(ios: false), isTrue);
  });
}
