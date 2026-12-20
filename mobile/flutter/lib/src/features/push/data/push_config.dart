// The analyzer reads dart-define values as their defaults.
// ignore_for_file: avoid_redundant_argument_values
/// The public Firebase project values one flavor's build carries
/// (`--dart-define-from-file=env/<flavor>.json`); none is a secret. With any
/// missing, push is off in that build.
class PushConfig {
  const PushConfig({
    this.apiKey = '',
    this.iosApiKey = '',
    this.projectId = '',
    this.senderId = '',
    this.iosAppId = '',
    this.androidAppId = '',
  });

  factory PushConfig.fromEnvironment() => const PushConfig(
    apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
    iosApiKey: String.fromEnvironment('FIREBASE_API_KEY_IOS'),
    projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
    senderId: String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'),
    iosAppId: String.fromEnvironment('FIREBASE_APP_ID_IOS'),
    androidAppId: String.fromEnvironment('FIREBASE_APP_ID_ANDROID'),
  );

  /// The Android app registration's API key (`FIREBASE_API_KEY`).
  final String apiKey;

  /// The iOS app registration's API key (`FIREBASE_API_KEY_IOS`). Each app
  /// registration has its own key, restricted to that app; an iOS build never
  /// uses the Android key.
  final String iosApiKey;
  final String projectId;
  final String senderId;
  final String iosAppId;
  final String androidAppId;

  /// The Firebase app id of the platform the app runs on; empty for a
  /// platform with no push.
  String appIdFor({required bool ios}) => ios ? iosAppId : androidAppId;

  /// The API key of the platform the app runs on; empty for a platform with
  /// no push.
  String apiKeyFor({required bool ios}) => ios ? iosApiKey : apiKey;

  /// Whether this platform's registration is complete.
  bool isCompleteFor({required bool ios}) =>
      apiKeyFor(ios: ios).isNotEmpty &&
      projectId.isNotEmpty &&
      senderId.isNotEmpty &&
      appIdFor(ios: ios).isNotEmpty;
}
