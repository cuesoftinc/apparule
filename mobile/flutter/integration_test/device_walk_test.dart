import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/l10n/locale_controller.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/theme/theme_mode_controller.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../test/helpers/boot_app.dart';
import '../test/helpers/in_memory_persistence.dart';

/// Device route sweep: every static and sample-parameterised route, as each
/// persona, under theme, text scale and language variants, reporting
/// framework errors (overflow, exceptions) per route. Never fails: it
/// prints `WALK` lines that the host script reads.
/// Select with `--dart-define=WALK=<persona>:<theme>:<scale>:<lang>`.
const String walkVariants = String.fromEnvironment(
  'WALK',
  defaultValue:
      'shopper:light:1.0:en,designer:dark:1.0:en,shopper:light:2.0:en,'
      'designer:dark:2.0:en,shopper:light:1.0:ar,designer:dark:1.3:ar,shopper:dark:2.0:ar',
);

const List<String> _paths = <String>[
  '/',
  '/notifications',
  '/messages',
  '/messages/new',
  '/messages/conv-obi',
  '/messages/order/1042',
  '/discover',
  '/measure',
  '/reels',
  '/profile',
  '/profile/edit',
  '/profile/temi.adeyemi',
  '/profile/maisonadaora',
  '/profile/maisonadaora/followers',
  '/profile/maisonadaora/following',
  '/orders',
  '/orders/1042',
  '/settings',
  '/settings/notifications',
  '/settings/privacy',
  '/settings/privacy/blocked',
  '/settings/account',
  '/settings/appearance',
  '/settings/help',
  '/settings/roles',
  '/settings/measurement-sharing',
  '/settings/parent-approval',
  '/studio',
  '/studio/clients',
  '/earnings',
  '/vault',
  '/capture/guide',
  '/capture/manual',
  '/welcome',
  '/post/post-adaora-ivory-mermaid',
  '/post/post-adaora-ivory-mermaid/comments',
  '/create/post',
  '/create/story',
  '/create/reel',
  '/request/post-adaora-ivory-mermaid',
  '/try-on/post-adaora-ivory-mermaid',
  '/designer/sketch',
  '/designer/onboarding',
  '/designer/onboarding/payout',
  '/stories/own',
  '/stories/maisonadaora',
  '/runways',
  '/live/go',
  '/live/live-adaora-runway',
  '/live/live-marchetti-replay',
  '/events',
  '/events/new',
  '/events/mine',
  '/events/evt-afw-bridal',
  '/events/evt-afw-bridal/edit',
  '/events/evt-afw-bridal/tickets',
  '/events/evt-afw-bridal/invites',
  '/events/evt-afw-bridal/attendees',
  '/events/evt-afw-bridal/press-kit',
  '/events/evt-afw-bridal/press',
  '/tickets',
  '/event-invites',
  '/fashion-weeks',
  '/fashion-weeks/fw-lagos-2027',
  '/ads',
  '/ads/new',
  '/ads/receipts',
  '/ads/cmp-adaora-cape',
  '/ads/cmp-adaora-cape/review',
  '/ads/cmp-adaora-cape/edit',
  '/ads/cmp-adaora-cape/pay',
  '/ads/cmp-adaora-cape/end',
  '/ads/cmp-adaora-cape/add-budget',
  '/press',
  '/press/replays',
  '/press-kit/designer/maisonadaora',
  '/buyer',
  '/wholesale/inquiries',
  '/wholesale/settings',
  '/wholesale/maisonadaora',
  '/models',
  '/models/edit',
  '/bookings',
];

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final variant in walkVariants.split(',')) {
    final parts = variant.split(':');
    final persona = parts[0] == 'designer'
        ? ViewerPersona.designer
        : ViewerPersona.shopper;
    final dark = parts[1] == 'dark';
    final scale = double.parse(parts[2]);
    final lang = parts[3];

    testWidgets('walk $variant', (tester) async {
      final errors = <String>[];
      final failures = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        errors.add(_describe(details));
      };
      binding.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(binding.platformDispatcher.clearTextScaleFactorTestValue);
      final persistence = InMemoryPersistenceService()
        ..sessionToken = AuthRepositoryFake.fakeSessionToken;
      await pumpBootedApp(
        tester,
        settle: false,
        viewerPersona: persona,
        persistenceService: persistence,
        preferences: <String, Object>{
          AgeConsentRepositoryFake.doneKeyFor(
            AuthRepositoryFake.seedSession.uid,
          ): true,
        },
      );
      await _settle(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ApparuleApp)),
      );
      await container
          .read(themeModeControllerProvider.notifier)
          .set(dark ? ThemeMode.dark : ThemeMode.light);
      await container.read(localeControllerProvider.notifier).set(lang);
      await _settle(tester);

      final router = routerOf(tester);
      if (errors.isNotEmpty) {
        failures.add('boot: ${errors.toSet().first}');
      }

      for (final path in _paths) {
        errors.clear();
        try {
          router.go(path);
          await _settle(tester);
        } on Object catch (e) {
          errors.add('thrown: ${e.toString().split('\n').first}');
        }
        final here = router.routerDelegate.currentConfiguration.uri.toString();
        final tag = '$variant $path';
        if (errors.isEmpty) {
          debugPrint('WALK OK $tag at=$here');
        } else {
          failures.add('$path: ${errors.toSet().first}');
          debugPrint(
            'WALK ERR $tag at=$here :: ${errors.toSet().take(3).join(' | ')}',
          );
          debugPrint(
            'WALKSHOT ${tag.replaceAll(RegExp('[^A-Za-z0-9.]+'), '_')}',
          );
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 1800)),
          );
        }
      }
      FlutterError.onError = previous;
      debugPrint('WALK DONE $variant');
      expect(failures, isEmpty, reason: 'screens with framework errors');
    }, timeout: const Timeout(Duration(minutes: 40)));
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  await tester
      .pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 4),
      )
      .catchError((Object _) => 0);
}

String _describe(FlutterErrorDetails details) {
  final first = details.exceptionAsString().split('\n').first;
  final where = RegExp(
    r'lib/src/\S+\.dart:\d+:\d+',
  ).firstMatch(details.toString())?.group(0);
  return where == null ? first : '$first @ $where';
}
