// The analyzer reads dart-define values as their defaults.
// ignore_for_file: avoid_redundant_argument_values
/// The public Firebase project values one flavor's build carries
/// (`--dart-define-from-file=env/<flavor>.json`); none is a secret. With any
/// missing, push is off in that build.
class PushConfig {
  const PushConfig({
    this.apiKey = '',
    this.projectId = '',
    this.senderId = '',
    this.iosAppId = '',
    this.androidAppId = '',
  });

  factory PushConfig.fromEnvironment() => const PushConfig(
    apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
    projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
    senderId: String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'),
    iosAppId: String.fromEnvironment('FIREBASE_APP_ID_IOS'),
    androidAppId: String.fromEnvironment('FIREBASE_APP_ID_ANDROID'),
  );

  final String apiKey;
  final String projectId;
  final String senderId;
  final String iosAppId;
  final String androidAppId;

  /// The Firebase app id of the platform the app runs on; empty for a
  /// platform with no push.
  String appIdFor({required bool ios}) => ios ? iosAppId : androidAppId;

  /// Whether this platform's registration is complete.
  bool isCompleteFor({required bool ios}) =>
      apiKey.isNotEmpty &&
      projectId.isNotEmpty &&
      senderId.isNotEmpty &&
      appIdFor(ios: ios).isNotEmpty;
}
