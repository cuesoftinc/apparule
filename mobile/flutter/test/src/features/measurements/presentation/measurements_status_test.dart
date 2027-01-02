import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/measurements_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Measurement _m(String name, double? confidence) => Measurement(
  id: name,
  name: name,
  valueCm: 80,
  confidence: confidence,
);

Future<AppFitReadout> _status(
  WidgetTester tester,
  List<Measurement> measurements,
) async {
  late AppFitReadout readout;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) {
          return readout = measurementsStatus(
            context,
            measurements: measurements,
            settled: (fit: AppFit.fits, title: 'Up to Date', detail: 'Fresh'),
          );
        },
      ),
    ),
  );
  return readout;
}

/// The one status rule of the capture result and the vault on every width:
/// a value to verify is the status, never a settled one beside it.
void main() {
  test('a value to verify is one under the low-confidence line', () {
    expect(needsVerify(_m('waist', 0.68)), isTrue);
    expect(needsVerify(_m('waist', kLowConfidence)), isFalse);
    expect(needsVerify(_m('waist', null)), isFalse);
  });

  testWidgets('no value to verify keeps the settled status', (tester) async {
    final readout = await _status(tester, <Measurement>[
      _m('bust', 0.9),
      _m('waist', null),
    ]);
    expect(readout.title, 'Up to Date');
    expect(readout.fit, AppFit.fits);
  });

  testWidgets('one value to verify is the status', (tester) async {
    final readout = await _status(tester, <Measurement>[
      _m('bust', 0.9),
      _m('waist', 0.68),
    ]);
    expect(readout.title, '1 Field to Verify');
    expect(
      readout.detail,
      'These are less certain. You may want to confirm them.',
    );
    expect(readout.fit, AppFit.tight);
  });

  testWidgets('several values to verify are counted', (tester) async {
    final readout = await _status(tester, <Measurement>[
      _m('bust', 0.5),
      _m('waist', 0.68),
    ]);
    expect(readout.title, '2 Fields to Verify');
  });
}
