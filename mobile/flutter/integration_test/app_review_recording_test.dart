import 'package:apparule/src/app/bootstrap.dart';
import 'package:apparule/src/app/prod_overrides.dart';
import 'package:apparule/src/core/telemetry/telemetry_config.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/review_flow.dart';

/// The App Review screen recording: the prod flavor against the production
/// API, driven at a human pace on a physical iPhone by
/// `tool/review_recording.sh`. The one define, optional, is `NEW_EMAIL` (a
/// throwaway account registered and deleted at the end). The review account
/// is never a define: the host driver hands its address and code over at run
/// time, or the owner types the code on the phone.
const String _newEmail = String.fromEnvironment('NEW_EMAIL');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerReviewExtensions();

  patrolWidgetTest(
    'App Review flow on the production API',
    config: reviewConfig,
    ($) async {
      // ignore: avoid_redundant_argument_values, NEW_EMAIL is set per run.
      const env = ReviewFlowEnv(newEmail: _newEmail);
      // A reinstall keeps the iOS keychain, so start from a first launch.
      final semantics = $.tester.ensureSemantics();
      await const FlutterSecureStorage().deleteAll();
      await (await SharedPreferences.getInstance()).clear();
      await bootstrap(
        flavor: AppFlavor.prod,
        overrides: prodOverrides(
          apiUrl: const String.fromEnvironment('API_URL'),
          // ignore: avoid_redundant_argument_values, unset unless a run sets it.
          capturePhotos: const String.fromEnvironment('CAPTURE_PHOTOS'),
        ),
        telemetry: const TelemetryConfig(env: 'production'),
      );
      await $.pump(const Duration(seconds: 2));
      await runReviewFlow($, env);
      semantics.dispose();
    },
    timeout: const Timeout(Duration(minutes: 30)),
  );
}
