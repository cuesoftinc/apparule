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

/// Role flows: each role fills its own forms and submits them, then reloads
/// the screen to read the answer back. Prints `FLOW` lines with the visible
/// text after each step for a person to read, and fails on any framework
/// error. Select with
/// `--dart-define=FLOWS=<persona>:<theme>:<scale>:<lang>,...`.
const String flowVariants = String.fromEnvironment(
  'FLOWS',
  defaultValue:
      'shopper:light:1.0:en,shopper:dark:2.0:ar,press:light:1.0:en,'
      'buyer:light:1.0:en,model:light:1.0:en,'
      'organiser:light:1.0:en,staff:light:1.0:en,'
      'press:dark:2.0:ar,buyer:dark:2.0:ar,model:dark:2.0:ar,'
      'organiser:dark:2.0:ar,staff:dark:2.0:ar',
);

/// A step: go to [route], fill every text field, then tap the first of
/// [taps] found. A route with no taps only reads.
class _Step {
  const _Step(this.route, [this.taps = const <String>[]]) : fill = true;

  /// A step that only reads [route]: no field is filled, nothing is tapped.
  const _Step.readOnly(this.route) : taps = const <String>[], fill = false;

  final String route;
  final List<String> taps;
  final bool fill;
}

const Map<String, List<_Step>> _plans = <String, List<_Step>>{
  'shopper': <_Step>[
    _Step.readOnly('/messages/conv-obi'),
    _Step.readOnly('/messages/order/1042'),
    _Step('/orders'),
  ],
  'press': <_Step>[
    _Step('/press', <String>['Save']),
    _Step('/press'),
    _Step('/press/replays'),
    _Step('/events/evt-afw-bridal/press', <String>[
      'Ask for a Pass',
      'Request Pass',
      'Request Accreditation',
    ]),
    _Step('/events/evt-afw-bridal/press-kit'),
    _Step('/press-kit/designer/maisonadaora'),
  ],
  'buyer': <_Step>[
    _Step('/buyer', <String>['Save']),
    _Step('/buyer'),
    _Step('/wholesale/maisonadaora', <String>[
      'Ask for a Line Sheet',
      'Request Line Sheet',
      'Send Inquiry',
    ]),
    _Step('/wholesale/inquiries'),
  ],
  'model': <_Step>[
    _Step('/models/edit', <String>['Save']),
    _Step('/models/edit'),
    _Step('/models/ines.benali'),
    _Step('/bookings', <String>['Accept']),
    _Step('/bookings', <String>['Decline']),
    _Step('/bookings', <String>['Cancel Booking']),
  ],
  'organiser': <_Step>[
    _Step('/events/new', <String>['Publish Event']),
    _Step('/events/mine'),
    _Step('/events/new', <String>['Save Draft']),
    _Step('/events/mine'),
    _Step('/tickets'),
    _Step('/event-invites'),
  ],
  'staff': <_Step>[
    _Step('/events/new', <String>['Publish Event']),
    _Step('/events/mine'),
  ],
};

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final variant in flowVariants.split(',')) {
    final parts = variant.split(':');
    final persona = ViewerPersona.parse(parts[0]);
    final dark = parts[1] == 'dark';
    final scale = double.parse(parts[2]);
    final lang = parts[3];

    testWidgets('flows $variant', (tester) async {
      final semantics = tester.ensureSemantics();
      final errors = <String>[];
      final failures = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        errors.add(_describe(details));
      };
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
        var n = 0;
        for (final step in _plans[persona.name] ?? const <_Step>[]) {
          n++;
          errors.clear();
          router.go(step.route);
          await _settle(tester);
          debugPrint('FLOW $variant #$n ${step.route} OPEN ${_texts(tester)}');
          await _shot(variant, n, 'open');
          if (step.fill) await _fill(tester);
          for (final label in step.taps) {
            final target = find.bySemanticsLabel(label);
            if (target.evaluate().isEmpty) continue;
            await tester.ensureVisible(target.first);
            await tester.tap(target.first, warnIfMissed: false);
            await _settle(tester);
            final at = router.routerDelegate.currentConfiguration.uri;
            debugPrint(
              'FLOW $variant #$n ${step.route} TAP "$label" -> $at '
              '${_texts(tester)}',
            );
            await _shot(variant, n, 'after');
            break;
          }
          if (errors.isNotEmpty) {
            failures.add('${step.route}: ${errors.toSet().first}');
            debugPrint('FLOW ERR $variant #$n ${errors.toSet().first}');
          }
        }
      } on Object catch (e, st) {
        debugPrint('FLOW THROWN $variant $e\n$st');
        failures.add('threw: $e');
      }
      FlutterError.onError = previous;
      binding.platformDispatcher.clearTextScaleFactorTestValue();
      semantics.dispose();
      debugPrint('FLOW DONE $variant');
      expect(failures, isEmpty, reason: 'steps that raised errors');
    }, timeout: const Timeout(Duration(minutes: 60)));
  }
}

Future<void> _shot(String variant, int n, String when) async {
  final name = 'flow_${variant}_${n}_$when'.replaceAll(
    RegExp('[^A-Za-z0-9._]+'),
    '_',
  );
  debugPrint('WALKSHOT $name');
  await Future<void>.delayed(const Duration(milliseconds: 1500));
}

Future<void> _fill(WidgetTester tester) async {
  final fields = find.byType(EditableText);
  for (var i = 0; i < fields.evaluate().length; i++) {
    final field = fields.at(i);
    final editable = tester.widget<EditableText>(field);
    if (editable.controller.text.isNotEmpty) continue;
    final kind = editable.keyboardType;
    final text = kind == TextInputType.url
        ? 'https://example.com/qa'
        : kind == TextInputType.number
        ? '12'
        : 'QA sample text';
    try {
      await tester.ensureVisible(field);
      await tester.enterText(field, text);
      await tester.pump(const Duration(milliseconds: 200));
    } on Object catch (_) {}
  }
}

String _texts(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? t.textSpan?.toPlainText())
    .whereType<String>()
    .take(40)
    .toList()
    .toString();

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

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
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
