import 'package:apparule/src/app/bootstrap.dart';
import 'package:apparule/src/app/prod_overrides.dart';
import 'package:apparule/src/core/telemetry/telemetry_config.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/journey_flow.dart';
import 'helpers/journey_host.dart';
import 'helpers/review_flow.dart';

/// The customer journey on an Android emulator or an iOS simulator: the prod
/// flavor against the API the `API_URL` define names (staging in
/// `.github/workflows/mobile-journey.yml`), driven by
/// `test_driver/mobile_journey_driver.dart` through `tool/mobile_journey.sh`.
/// The sign-in address and code are handed over at run time, never compiled
/// in. It places no order and deletes no account; the measurement set and the
/// try-on pictures it makes, it deletes. The skin tone it gives the account,
/// and Woman or Man where a picture needs one, stay.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerReviewExtensions();
  final host = JourneyHost()..register();

  patrolWidgetTest(
    'customer journey',
    config: reviewConfig,
    ($) async {
      final semantics = $.tester.ensureSemantics();
      // A reinstall keeps the iOS keychain, so start from a first launch.
      await const FlutterSecureStorage().deleteAll();
      await (await SharedPreferences.getInstance()).clear();
      await bootstrap(
        flavor: AppFlavor.prod,
        overrides: prodOverrides(
          apiUrl: const String.fromEnvironment('API_URL'),
        ),
        telemetry: const TelemetryConfig(env: 'staging'),
      );
      await $.pump(const Duration(seconds: 2));
      await runJourney(
        $,
        signInConfigured: () => host.signInConfigured,
        shoot: (name) => host.shot($, name),
        report: host.report,
      );
      semantics.dispose();
    },
    timeout: const Timeout(Duration(minutes: 40)),
  );
}
