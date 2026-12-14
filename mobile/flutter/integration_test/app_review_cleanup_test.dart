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

/// Undoes what an interrupted App Review recording can leave on the review
/// account: a block and a like. Run `tool/review_recording.sh` with
/// `TARGET` set to this file and `CAPTURE=none`.

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerReviewExtensions();

  patrolWidgetTest(
    'App Review account cleanup on the production API',
    config: reviewConfig,
    ($) async {
      const env = ReviewFlowEnv();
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
      await launchAndSignIn($, env);
      await unblockAccounts($, env);
      await tapLabel($, env, 'Reels');
      await pause($, env, 3);
      await maybeTapLabel($, env, 'Unlike');
      await pause($, env, 2);
      step('cleanup done');
      semantics.dispose();
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
