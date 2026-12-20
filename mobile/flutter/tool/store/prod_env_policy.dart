/// What a store build's `env/prod.json` may carry: the defines the app reads
/// that a release needs, and the dev-only switches that bring sample data,
/// fakes or state pictures into a build, which a store build never sets.
library;

/// How a store build treats one compile-time define.
enum StoreDefine {
  /// The release cannot work without it (push stays off without the Firebase
  /// project values, so a store build without them is refused).
  required,

  /// The release works without it; a store build sets it when the service
  /// exists (Datadog RUM stays off without both of its defines).
  optional,

  /// A dev-phone switch (fakes, sample data, state pictures); never in a
  /// store build.
  refused,
}

/// Every `String.fromEnvironment` name under `lib/`, classified. A define
/// the app starts reading must be added here (prod_env_policy_test.dart).
const Map<String, StoreDefine> appDefines = <String, StoreDefine>{
  'API_URL': StoreDefine.required,
  'APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER': StoreDefine.required,
  'CAPTURE_PHOTOS': StoreDefine.refused,
  'DD_APPLICATION_ID': StoreDefine.optional,
  'DD_CLIENT_TOKEN': StoreDefine.optional,
  'FIREBASE_API_KEY': StoreDefine.required,
  'FIREBASE_API_KEY_IOS': StoreDefine.required,
  'FIREBASE_APP_ID_ANDROID': StoreDefine.required,
  'FIREBASE_APP_ID_IOS': StoreDefine.required,
  'FIREBASE_MESSAGING_SENDER_ID': StoreDefine.required,
  'FIREBASE_PROJECT_ID': StoreDefine.required,
  'HIDE_SIGN_IN_PROVIDERS': StoreDefine.refused,
  'LANDING_BARE': StoreDefine.refused,
  'SAMPLE_DISCOVER': StoreDefine.refused,
  'SAMPLE_MESSAGES': StoreDefine.refused,
  'SAMPLE_NOTIFICATIONS': StoreDefine.refused,
  'SAMPLE_REELS': StoreDefine.refused,
  'SAMPLE_SETTINGS': StoreDefine.refused,
  'SAMPLE_STORIES': StoreDefine.refused,
  'SAMPLE_VIEWER': StoreDefine.refused,
  'SOCIAL_FAKE': StoreDefine.refused,
};

/// The production API every store build talks to.
const String storeApiUrl = 'https://api.apparule.com';

/// The Google Cloud project the Play Console links `io.cuesoft.apparule` to.
const String storePlayIntegrityProject = '761227574628';

/// Every reason [env] is not a store build's `env/prod.json`; empty when it
/// is one. [apiUrl] is the backend the build must talk to.
List<String> prodEnvViolations(
  Map<String, Object?> env, {
  String apiUrl = storeApiUrl,
}) {
  final problems = <String>[];
  for (final entry in env.entries) {
    final kind = appDefines[entry.key];
    if (kind == null) {
      problems.add(
        '${entry.key} is not on the store allowlist '
        '(the defines the app reads)',
      );
    } else if (kind == StoreDefine.refused) {
      problems.add('${entry.key} is a dev-phone switch, not for a store build');
    } else if (entry.value is! String || (entry.value! as String).isEmpty) {
      problems.add('${entry.key} must be a non-empty string');
    }
  }
  for (final entry in appDefines.entries) {
    if (entry.value == StoreDefine.required && !env.containsKey(entry.key)) {
      problems.add('${entry.key} is missing');
    }
  }
  final url = env['API_URL'];
  if (url is String && url.isNotEmpty) {
    if (url != apiUrl) {
      problems.add('API_URL is $url, the store build talks to $apiUrl');
    }
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.path.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      problems.add('API_URL must be an https origin with no path');
    }
  }
  final project = env['APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER'];
  if (project is String &&
      project.isNotEmpty &&
      project != storePlayIntegrityProject) {
    problems.add(
      'APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER is $project, Play links '
      'the app to $storePlayIntegrityProject',
    );
  }
  return problems;
}
