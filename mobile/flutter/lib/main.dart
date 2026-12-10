import 'package:apparule/src/app/bootstrap.dart';
import 'package:apparule/src/app/prod_overrides.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:apparule/src/features/push/data/push_config.dart';

/// prod entrypoint (the default): bare applicationId
/// `io.cuesoft.apparule`, env from your secrets manager
/// (`--dart-define-from-file=env/prod.json`, see env/README.md).
///
/// That file also carries `APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER`,
/// which the emailed-code device check on Android reads.
Future<void> main() => bootstrap(
  flavor: AppFlavor.prod,
  overrides: prodOverrides(
    apiUrl: const String.fromEnvironment('API_URL'),
    // ignore: avoid_redundant_argument_values, the define is unset in a store build.
    socialFake: const String.fromEnvironment('SOCIAL_FAKE'),
    // ignore: avoid_redundant_argument_values, the define is unset in a store build.
    capturePhotos: const String.fromEnvironment('CAPTURE_PHOTOS'),
    push: PushConfig.fromEnvironment(),
  ),
);
