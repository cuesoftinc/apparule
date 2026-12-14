import 'dart:ui' show Size;

import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol_finders/patrol_finders.dart';

import '../../integration_test/helpers/review_flow.dart';
import '../helpers/boot_app.dart';
import '../helpers/in_memory_persistence.dart';

/// The App Review recording's script on the fakes, as an iPhone: proves its
/// finders against the current screens before the owner records on a phone.
void main() {
  patrolWidgetTest(
    'the App Review flow walks on the fakes',
    config: reviewConfig,
    (
      $,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      $.tester.view.physicalSize = const Size(1206, 2622);
      $.tester.view.devicePixelRatio = 3;
      addTearDown($.tester.view.reset);
      final semantics = $.tester.ensureSemantics();
      await pumpBootedApp(
        $.tester,
        settle: false,
        persistenceService: InMemoryPersistenceService(),
        preferences: <String, Object>{
          'onboarding_seen': false,
          AgeConsentRepositoryFake.doneKeyFor(
            AuthRepositoryFake.seedSession.uid,
          ): false,
        },
      );
      await $.pumpAndTrySettle();
      debugReviewAccount(
        'review@example.com',
        AuthRepositoryFake.fakeEmailCode,
      );
      const env = ReviewFlowEnv(
        beat: Duration(milliseconds: 100),
        keyDelay: Duration(milliseconds: 5),
        hostCodeWait: Duration(milliseconds: 200),
        ownerWait: Duration(seconds: 2),
      );
      try {
        await runReviewFlow($, env);
      } finally {
        semantics.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
