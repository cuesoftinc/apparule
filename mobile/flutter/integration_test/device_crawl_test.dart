import 'dart:ui' show Tristate;

import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/l10n/locale_controller.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/theme/theme_mode_controller.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../test/helpers/boot_app.dart';
import '../test/helpers/in_memory_persistence.dart';

/// Device crawl: on every screen of a role, taps each tappable control (read
/// from the semantics tree, so buttons, tiles, chips, icons and gesture
/// areas all count), one level deep and one level further on the role's own
/// screens, from a fresh load each time. Checks that nothing raises a
/// framework error and notes where a way back is missing. Destructive
/// controls are skipped. Prints `CRAWL` lines for the host script and fails
/// on any error.
/// Select with `--dart-define=CRAWL=<persona>:<theme>:<scale>:<lang>,...`.
const String crawlVariants = String.fromEnvironment(
  'CRAWL',
  defaultValue: 'shopper:light:1.0:en,designer:dark:2.0:ar',
);

/// A comma list of screens that replaces the shared ones; the role's own
/// screens are always crawled.
const String crawlRoots = String.fromEnvironment('CRAWL_ROOTS');

/// Writes a screenshot marker for every screen the crawl reaches.
const bool crawlShots = bool.fromEnvironment('CRAWL_SHOTS');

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

/// The screens only a role reaches, crawled one level deeper.
const Map<String, List<String>> _roleRoots = <String, List<String>>{
  'organiser': <String>[
    '/settings/roles',
    '/events/new',
    '/events/mine',
    '/events/evt-afw-bridal/edit',
    '/events/evt-afw-bridal/tickets',
    '/events/evt-afw-bridal/invites',
    '/events/evt-afw-bridal/attendees',
  ],
  'model': <String>[
    '/settings/roles',
    '/models/edit',
    '/bookings',
    '/models/ines.benali',
  ],
  'press': <String>[
    '/settings/roles',
    '/press/replays',
    '/events/evt-afw-bridal/press',
    '/events/evt-afw-bridal/press-kit',
    '/press-kit/designer/maisonadaora',
  ],
  'buyer': <String>[
    '/settings/roles',
    '/wholesale/inquiries',
    '/wholesale/settings',
    '/wholesale/maisonadaora',
  ],
  'staff': <String>['/events/new', '/events/mine', '/live/go'],
  'designer': <String>[
    '/earnings',
    '/ads/new',
    '/events/new',
    '/events/mine',
    '/live/go',
    '/designer/onboarding',
    '/studio/clients',
  ],
};

const Set<String> _tabs = <String>{
  '/',
  '/discover',
  '/measure',
  '/reels',
  '/profile',
};

final RegExp _skip = RegExp(
  'log ?out|sign ?out|delete|remove|end |submit|pay|block|report|clear|'
  'discard|cancel|unfollow|disconnect|purchase|boost|go live|post now|'
  'تسجيل|حذف',
  caseSensitive: false,
);

class _Hit {
  _Hit(this.key, this.label, this.center);

  final String key;
  final String label;
  final Offset center;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final variant in crawlVariants.split(',')) {
    final parts = variant.split(':');
    final persona = ViewerPersona.parse(parts[0]);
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
      final semantics = tester.ensureSemantics();
      binding.platformDispatcher.textScaleFactorTestValue = scale;
      try {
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

        Future<bool> replay(String root, List<String> path) async {
          await container
              .read(themeModeControllerProvider.notifier)
              .set(dark ? ThemeMode.dark : ThemeMode.light);
          await container.read(localeControllerProvider.notifier).set(lang);
          tester
              .state<NavigatorState>(find.byType(Navigator).first)
              .popUntil((route) => route.isFirst);
          await tester.pump(const Duration(milliseconds: 400));
          router.go(root);
          await _settle(tester);
          for (final key in path) {
            final hit = _hits(tester).where((h) => h.key == key).firstOrNull;
            if (hit == null) return false;
            await tester.tapAt(hit.center);
            await _settle(tester);
          }
          return true;
        }

        final roleRoots = _roleRoots[persona.name] ?? const <String>[];
        final roots = <String>[
          if (crawlRoots.isEmpty) ..._roots else ...crawlRoots.split(','),
          ...roleRoots,
        ];
        for (final root in roots) {
          final deep = roleRoots.contains(root) && lang == 'en';
          router.go(root);
          await _settle(tester);
          final first = _hits(tester);
          debugPrint(
            'CRAWL START $variant $root controls=${first.length} deep=$deep',
          );
          if (crawlShots) await _shot(tester, '${variant}_$root');
          for (var i = 0; i < first.length && i < 14; i++) {
            errors.clear();
            if (!await replay(root, const <String>[])) break;
            final all = _hits(tester);
            if (i >= all.length) break;
            final hit = all[i];
            if (_skip.hasMatch(hit.label)) {
              debugPrint('CRAWL SKIP $variant $root #$i "${hit.label}"');
              continue;
            }
            final before = all.map((h) => h.key).toSet();
            try {
              await tester.tapAt(hit.center);
              await _settle(tester);
            } on Object catch (e) {
              errors.add('thrown: ${e.toString().split('\n').first}');
            }
            final at = router.routerDelegate.currentConfiguration.uri
                .toString();
            final canBack = router.canPop();
            final tag =
                '$variant $root #$i "${hit.label}" -> $at back=$canBack';
            if (errors.isEmpty) {
              debugPrint('CRAWL OK $tag');
            } else {
              await _fail(tester, failures, errors, tag, root, i, variant);
            }
            if (at != root && !canBack && !_tabs.contains(at)) {
              debugPrint('CRAWL NOBACK $tag');
              if (crawlShots) {
                await _shot(tester, '${variant}_noback_${root}_$i');
              }
            }
            if (crawlShots && at != root) {
              await _shot(tester, '${variant}_${root}_$i');
            }
            if (!deep) continue;
            final children = _hits(
              tester,
            ).where((h) => !before.contains(h.key)).take(4).toList();
            for (final child in children) {
              errors.clear();
              if (_skip.hasMatch(child.label)) continue;
              if (!await replay(root, <String>[hit.key])) break;
              final again = _hits(
                tester,
              ).where((h) => h.key == child.key).firstOrNull;
              if (again == null) continue;
              try {
                await tester.tapAt(again.center);
                await _settle(tester);
              } on Object catch (e) {
                errors.add('thrown: ${e.toString().split('\n').first}');
              }
              final at2 = router.routerDelegate.currentConfiguration.uri
                  .toString();
              final tag2 =
                  '$variant $root #$i > "${child.label}" -> $at2 '
                  'back=${router.canPop()}';
              if (errors.isEmpty) {
                debugPrint('CRAWL OK $tag2');
              } else {
                await _fail(tester, failures, errors, tag2, root, i, variant);
              }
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
      semantics.dispose();
      debugPrint('CRAWL DONE $variant');
      expect(failures, isEmpty, reason: 'controls that raised errors');
    }, timeout: const Timeout(Duration(minutes: 150)));
  }
}

Future<void> _fail(
  WidgetTester tester,
  List<String> failures,
  List<String> errors,
  String tag,
  String root,
  int i,
  String variant,
) async {
  failures.add('$tag: ${errors.toSet().first}');
  debugPrint('CRAWL ERR $tag :: ${errors.toSet().first}');
  final name = 'crawl_${variant}_${root}_$i'.replaceAll(
    RegExp('[^A-Za-z0-9._]+'),
    '_',
  );
  debugPrint('WALKSHOT $name');
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 1800)),
  );
}

Future<void> _shot(WidgetTester tester, String name) async {
  final clean = 'step_$name'.replaceAll(RegExp('[^A-Za-z0-9._]+'), '_');
  debugPrint('WALKSHOT $clean');
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 1500)),
  );
}

String _describe(FlutterErrorDetails details) {
  final first = details.exceptionAsString().split('\n').first;
  final where = RegExp(
    r'lib/src/\S+\.dart:\d+:\d+',
  ).firstMatch(details.toString())?.group(0);
  final frame = RegExp(
    r'package:apparule/\S+\.dart \d+:\d+',
  ).firstMatch('${details.stack}')?.group(0);
  final at = where ?? frame;
  return at == null ? first : '$first @ $at';
}

/// Every tappable semantics node on screen, top to bottom.
List<_Hit> _hits(WidgetTester tester) {
  final owner = tester.binding.renderViews.first.owner?.semanticsOwner;
  final root = owner?.rootSemanticsNode;
  if (root == null) return const <_Hit>[];
  final view = tester.view;
  final logicalWidth = view.physicalSize.width / view.devicePixelRatio;
  final logicalHeight = view.physicalSize.height / view.devicePixelRatio;
  final rootRect = MatrixUtils.transformRect(_toGlobal(root), root.rect);
  final unit = rootRect.width / logicalWidth;
  final out = <_Hit>[];
  final seen = <String>{};
  void walk(SemanticsNode node) {
    final data = node.getSemanticsData();
    final tappable =
        data.hasAction(SemanticsAction.tap) &&
        !data.flagsCollection.isHidden &&
        data.flagsCollection.isEnabled != Tristate.isFalse;
    if (tappable) {
      final rect = MatrixUtils.transformRect(_toGlobal(node), node.rect);
      final c = rect.center / unit;
      final inside =
          c.dx > 1 && c.dy > 1 && c.dx < logicalWidth && c.dy < logicalHeight;
      if (inside && rect.width > 0 && rect.height > 0) {
        final label =
            (data.label.isNotEmpty
                    ? data.label
                    : data.tooltip.isNotEmpty
                    ? data.tooltip
                    : data.value)
                .replaceAll('\n', ' ');
        final key = '$label@${c.dx.round()},${c.dy.round()}';
        if (seen.add(key)) out.add(_Hit(key, label, c));
      }
    }
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  walk(root);
  out.sort((a, b) {
    final dy = a.center.dy.compareTo(b.center.dy);
    return dy != 0 ? dy : a.center.dx.compareTo(b.center.dx);
  });
  return out;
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

Matrix4 _toGlobal(SemanticsNode node) {
  var m = Matrix4.identity();
  for (SemanticsNode? n = node; n != null; n = n.parent) {
    final t = n.transform;
    if (t != null) m = t.multiplied(m);
  }
  return m;
}
