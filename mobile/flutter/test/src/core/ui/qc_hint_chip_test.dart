import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('QCHintChip', () {
    testWidgets('renders the safety refusal of a measurement photo', (
      tester,
    ) async {
      await tester.pumpApp(const QCHintChip(code: QcFailCode.refusedUnsafe));
      expect(
        find.text(
          'This photo can’t be used for measuring. It may show nudity, '
          'violence or hateful symbols. Retake it in fitted clothes.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('every code has its own guidance line, on both poses', (
      tester,
    ) async {
      late AppLocalizations l10n;
      await tester.pumpApp(
        Builder(
          builder: (context) {
            l10n = context.l10n;
            return const SizedBox();
          },
        ),
      );
      final lines = <String>[
        for (final code in QcFailCode.values) code.guidance(l10n),
      ];
      expect(lines.every((l) => l.trim().length > 10), isTrue);
      expect(lines.toSet(), hasLength(QcFailCode.values.length));
      for (final code in QcFailCode.values) {
        expect(code.guidanceFor(l10n, CapturePose.front), code.guidance(l10n));
        expect(code.guidanceFor(l10n, CapturePose.side), isNotEmpty);
      }
      expect(
        QcFailCode.armsPosition.guidanceFor(l10n, CapturePose.side),
        isNot(QcFailCode.armsPosition.guidance(l10n)),
      );
    });

    test('only the estimator refusal is about both photos', () {
      expect(
        QcFailCode.values.where((code) => code.failsBothPoses),
        <QcFailCode>[QcFailCode.notMeasurable],
      );
    });

    test('wire codes round-trip through fromWireName', () {
      expect(QcFailCode.fromWireName('not_frontal'), QcFailCode.notFrontal);
      for (final code in QcFailCode.values) {
        expect(QcFailCode.fromWireName(code.wireName), code);
      }
    });

    test('unknown wire codes map to null (additive-schema safe)', () {
      expect(QcFailCode.fromWireName('unknown_code'), isNull);
    });
  });
}
