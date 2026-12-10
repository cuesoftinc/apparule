import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/capture_option_card.dart';
import 'package:apparule/src/core/ui/capture_overlay.dart';
import 'package:apparule/src/core/ui/capture_results.dart';
import 'package:apparule/src/core/ui/guide_page.dart';
import 'package:apparule/src/core/ui/manual_measure_row.dart';
import 'package:apparule/src/core/ui/measurement_card.dart';
import 'package:apparule/src/core/ui/processing_card.dart';
import 'package:apparule/src/core/ui/processing_constellation.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/presentation/photo_check_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';

const _ar = Locale('ar');

Widget _surface(BuildContext context, BodyViewerSurfaceSpec spec) =>
    const SizedBox.expand();

Widget _photoCheck(QcFailCode code, CapturePose pose, {String? client}) =>
    Scaffold(
      body: PhotoCheckView(
        code: code,
        pose: pose,
        clientName: client,
        onBack: () {},
        onHelp: () {},
        onRetake: () {},
        onEnterManually: () {},
      ),
    );

void main() {
  group('measure screens in Arabic', () {
    testWidgets('photo check, own variant', (tester) async {
      await tester.pumpApp(
        _photoCheck(QcFailCode.armsPosition, CapturePose.side),
        locale: _ar,
      );
      expect(find.text('Arms are hiding your waist line'), findsNothing);
      expect(
        find.textContaining('Keep arms straight down at your sides'),
        findsNothing,
      );
      expect(find.text('الذراعان تخفيان خصرك'), findsOneWidget);
      expect(
        find.textContaining('اجعل ذراعيك مستقيمتين على جانبيك'),
        findsOneWidget,
      );
    });

    testWidgets('photo check, named client variant', (tester) async {
      await tester.pumpApp(
        _photoCheck(QcFailCode.noBody, CapturePose.front, client: 'Zainab'),
        locale: _ar,
      );
      expect(find.textContaining('We can’t see'), findsNothing);
      expect(
        find.text('لا يمكننا رؤية Zainab في الصورة'),
        findsOneWidget,
      );
    });

    testWidgets('photo check, named client side arms', (tester) async {
      await tester.pumpApp(
        _photoCheck(
          QcFailCode.armsPosition,
          CapturePose.side,
          client: 'Zainab',
        ),
        locale: _ar,
      );
      expect(find.textContaining('Arms are hiding'), findsNothing);
      expect(find.textContaining('Keep their arms'), findsNothing);
      expect(find.text('الذراعان تخفيان خصر Zainab'), findsOneWidget);
      expect(
        find.textContaining('اجعل ذراعيهما مستقيمتين'),
        findsOneWidget,
      );
    });

    testWidgets('QC hint chips', (tester) async {
      await tester.pumpApp(
        const Column(
          children: <Widget>[
            QCHintChip(code: QcFailCode.noBody),
            QCHintChip(
              code: QcFailCode.armsPosition,
              pose: CapturePose.side,
            ),
          ],
        ),
        locale: _ar,
      );
      expect(find.text('Make sure your whole body is visible'), findsNothing);
      expect(
        find.text('Let your arms hang relaxed at your sides'),
        findsNothing,
      );
      expect(find.text('تأكد من ظهور جسمك بالكامل'), findsOneWidget);
      expect(find.text('اترك ذراعيك مسترخيتين على جانبيك'), findsOneWidget);
    });

    testWidgets('capture overlay and countdown label', (tester) async {
      await tester.pumpApp(
        const SizedBox(
          width: 270,
          child: CaptureOverlay(guide: CaptureGuide.aligned),
        ),
        locale: _ar,
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Ready to Capture'), findsNothing);
      expect(find.text('جاهز للالتقاط'), findsOneWidget);
    });

    testWidgets('capture overlay searching instruction', (tester) async {
      await tester.pumpApp(
        const SizedBox(
          width: 270,
          child: CaptureOverlay(guide: CaptureGuide.searching),
        ),
        locale: _ar,
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Fit Your Whole Body in the Outline'), findsNothing);
      expect(find.text('ضع جسمك بالكامل داخل المخطط'), findsOneWidget);
    });

    testWidgets('guide page chips and option cards', (tester) async {
      await tester.pumpApp(
        const SingleChildScrollView(
          child: Column(
            children: <Widget>[
              SizedBox(
                height: 1400,
                child: GuidePage(
                  step: GuideStep.ready,
                  title: 't',
                  bullets: <String>['b'],
                ),
              ),
              CaptureOptionCard(mode: CaptureOptionMode.photoUpload),
              CaptureOptionCard(mode: CaptureOptionMode.manualEntry),
            ],
          ),
        ),
        locale: _ar,
      );
      expect(find.text('Tie hair back'), findsNothing);
      expect(find.text('Fitted clothes'), findsNothing);
      expect(find.text('Bare feet'), findsNothing);
      expect(find.text('Use your camera'), findsNothing);
      expect(find.text('Enter manually'), findsNothing);
      expect(find.text('اربط شعرك للخلف'), findsOneWidget);
      expect(find.text('ملابس ضيقة'), findsOneWidget);
      expect(find.text('قدمان حافيتان'), findsOneWidget);
      expect(find.text('استخدم الكاميرا'), findsOneWidget);
      expect(find.text('أدخل يدويًا'), findsOneWidget);
    });

    testWidgets('body viewer controls', (tester) async {
      await tester.pumpApp(
        const BodyViewer3D(modelSource: 'a.glb', surfaceBuilder: _surface),
        locale: _ar,
      );
      expect(find.text('3D Preview'), findsNothing);
      expect(find.text('Front'), findsNothing);
      expect(find.text('Side'), findsNothing);
      expect(find.text('Back'), findsNothing);
      expect(find.text('أمام'), findsWidgets);
    });

    testWidgets('processing states', (tester) async {
      await tester.pumpApp(
        const SingleChildScrollView(
          child: Column(
            children: <Widget>[
              SizedBox(
                width: 240,
                child: ProcessingConstellation(state: ProcessingState.failed),
              ),
              SizedBox(
                width: 361,
                child: ProcessingCard(
                  stage: ProcessingStage.failed,
                  title: 'x',
                  image: null,
                ),
              ),
            ],
          ),
        ),
        locale: _ar,
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Couldn’t measure — retake'), findsNothing);
      expect(find.text('Retry'), findsNothing);
      expect(find.text('تعذّر القياس — أعد الالتقاط'), findsOneWidget);
    });

    testWidgets('manual measure row, results and card', (tester) async {
      await tester.pumpApp(
        SingleChildScrollView(
          child: SizedBox(
            width: 360,
            child: Column(
              children: <Widget>[
                ManualMeasureRow(
                  name: 'shoulder_width',
                  valueCm: 42.5,
                  unit: MeasureUnit.cm,
                  onChanged: (_) {},
                  onUnitChanged: (_) {},
                ),
                const MeasurementCard(
                  name: 'chest',
                  valueCm: 90,
                  source: MeasurementSource.manual,
                  confidence: 0.5,
                ),
                CaptureResults(
                  confidences: const <double>[0.5, 0.9],
                  onSave: () {},
                  onRetake: () {},
                  children: const <Widget>[],
                ),
              ],
            ),
          ),
        ),
        locale: _ar,
      );
      expect(find.bySemanticsLabel('Switch to in'), findsNothing);
      expect(find.bySemanticsLabel('Shoulder width slider'), findsNothing);
      expect(find.text('Manual'), findsNothing);
      expect(find.text('Your measurements'), findsNothing);
      expect(find.text('1 low confidence'), findsNothing);
      expect(find.text('يدوي'), findsOneWidget);
      expect(find.text('قياساتك'), findsOneWidget);
      expect(find.text('1 بثقة منخفضة'), findsOneWidget);
      expect(find.text('ثقة منخفضة · 0.50'), findsOneWidget);
    });
  });
}
