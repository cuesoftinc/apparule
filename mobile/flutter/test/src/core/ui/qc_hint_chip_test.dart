import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('QCHintChip', () {
    testWidgets('renders the canonical guidance copy', (tester) async {
      await tester.pumpApp(const QCHintChip(code: QcFailCode.tooFar));
      expect(find.text('Move closer — fill more of the frame'), findsOneWidget);

      await tester.pumpApp(const QCHintChip(code: QcFailCode.notFrontal));
      expect(find.text('Face the camera straight on'), findsOneWidget);
    });

    testWidgets('renders the refusal copy for not_measurable', (tester) async {
      await tester.pumpApp(const QCHintChip(code: QcFailCode.notMeasurable));
      expect(
        find.text(
          'We couldn’t read your measurements — retake in fitted clothes, '
          'arms slightly away, plain background',
        ),
        findsOneWidget,
      );
    });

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
