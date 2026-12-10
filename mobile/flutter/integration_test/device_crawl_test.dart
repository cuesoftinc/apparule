import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/l10n/locale_controller.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/theme/theme_mode_controller.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../test/helpers/boot_app.dart';
import '../test/helpers/in_memory_persistence.dart';

/// Device crawl: on every top-level screen, taps each enabled control in
/// turn (from a fresh load of the screen), then checks the result raised no
/// framework error and that a way back exists. Destructive controls are
/// skipped. Prints `CRAWL` lines for the host script; fails on any error.
/// Select with `--dart-define=CRAWL=<persona>:<theme>:<scale>:<lang>,...`.
const String crawlVariants = String.fromEnvironment(
  'CRAWL',
  defaultValue: 'shopper:light:1.0:en,designer:dark:2.0:ar',
);

const List<String> _roots = <String>[
  '/',
  '/discover',
  '/measure',
  '/reels',
  '/profile',
  '/messages',
  '/notifications',
  '/orders',
  '/settings',
  '/studio',
  '/events',
  '/ads',
  '/vault',
  '/models',
  '/press',
  '/buyer',
];

final RegExp _skip = RegExp(
  'log ?out|sign ?out|delete|remove|end |submit|pay|block|report|clear|'
  'discard|cancel|unfollow|disconnect|purchase|boost|go live|post now|'
  'تسجيل|حذف',
  caseSensitive: false,
);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final variant in crawlVariants.split(',')) {
    final parts = variant.split(':');
    final persona = parts[0] == 'designer'
        ? ViewerPersona.designer
        : ViewerPersona.shopper;
    final dark = parts[1] == 'dark';
    final scale = double.parse(parts[2]);
    final lang = parts[3];

    testWidgets('crawl $variant', (tester) async {
      final errors = <String>[];
      final failures = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        errors.add(_describe(details));
      };
      binding.platformDispatcher.textScaleFactorTestValue = scale;
      await pumpBootedApp(
        tester,
        settle: false,
        viewerPersona: persona,
        persistenceService: InMemoryPersistenceService()
          ..sessionToken = AuthRepositoryFake.fakeSessionToken,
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
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;

      try {
        for (final root in _roots) {
          router.go(root);
          await _settle(tester);
          final total = _enabled(tester, size).length;
          debugPrint('CRAWL START $variant $root controls=$total');
          for (var i = 0; i < total && i < 30; i++) {
            router.go(root);
            await _settle(tester);
            errors.clear();
            final all = _enabled(tester, size);
            if (i >= all.length) break;
            final target = all[i];
            final label = _labelOf(tester, target);
            if (_skip.hasMatch(label)) {
              debugPrint('CRAWL SKIP $variant $root #$i "$label"');
              continue;
            }
            try {
              await tester.tap(
                find.byWidget(target.widget),
                warnIfMissed: false,
              );
              await _settle(tester);
            } on Object catch (e) {
              errors.add('thrown: ${e.toString().split('\n').first}');
            }
            final at = router.routerDelegate.currentConfiguration.uri
                .toString();
            final canBack = router.canPop();
            final moved = at != root || canBack;
            final tag = '$variant $root #$i "$label" -> $at back=$canBack';
            if (errors.isEmpty) {
              debugPrint('CRAWL OK $tag moved=$moved');
            } else {
              failures.add('$root #$i "$label": ${errors.toSet().first}');
              debugPrint('CRAWL ERR $tag :: ${errors.toSet().first}');
              debugPrint(
                'WALKSHOT ${'crawl_${variant}_${root}_$i'.replaceAll(
                  RegExp('[^A-Za-z0-9._]+'),
                  '_',
                )}',
              );
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 1800)),
              );
            }
          }
        }
      } on Object catch (e, st) {
        debugPrint('CRAWL THROWN $variant $e');
        debugPrint('$st');
        failures.add('crawl threw: $e');
      }
      FlutterError.onError = previous;
      binding.platformDispatcher.clearTextScaleFactorTestValue();
      debugPrint('CRAWL DONE $variant');
      expect(failures, isEmpty, reason: 'controls that raised errors');
    }, timeout: const Timeout(Duration(minutes: 90)));
  }
}

List<Element> _enabled(WidgetTester tester, Size screen) {
  final out = <Element>[];
  for (final e in find.byType(AppTapArea).evaluate()) {
    final w = e.widget as AppTapArea;
    if (w.onPressed == null) continue;
    final box = e.renderObject;
    if (box is! RenderBox || !box.attached || !box.hasSize) continue;
    final c = box.localToGlobal(box.size.center(Offset.zero));
    if (c.dx < 0 || c.dy < 0 || c.dx > screen.width || c.dy > screen.height) {
      continue;
    }
    out.add(e);
  }
  return out;
}

String _labelOf(WidgetTester tester, Element e) {
  final w = e.widget as AppTapArea;
  if (w.semanticLabel != null && w.semanticLabel!.isNotEmpty) {
    return w.semanticLabel!;
  }
  final texts = find.descendant(
    of: find.byWidget(w),
    matching: find.byType(Text),
  );
  for (final t in texts.evaluate()) {
    final d = (t.widget as Text).data;
    if (d != null && d.isNotEmpty) return d;
  }
  return '';
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  await tester
      .pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 3),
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
