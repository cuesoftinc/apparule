import 'dart:async';

import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/capture_overlay.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/core/ui/weight_field.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/features/measurements/presentation/capture_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/guide_screen.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_screen.dart';
import 'package:apparule/src/features/measurements/presentation/measurements_view.dart';
import 'package:apparule/src/features/measurements/presentation/photo_check_screen.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/features/profile/presentation/privacy_settings_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/height_boxes.dart';
import '../../../../helpers/notched.dart';

/// C6 two-pose capture over the fake camera (mobile-implementation.md
/// §10, M-10), in the new design: front "Step 1 of 2 · Front Photo" → side
/// "Step 1 of 2 · Side Photo" → processing → measurements list, the height
/// field and step, per-pose first-failure Photo Check with
/// retry-never-advances semantics, the permission-denied fallback, and
/// save-to-vault (C7).
///
/// Booted through the real router (the flow navigates); bounded pumps
/// where the viewfinder/constellation animate (MI-12 never settles).
void main() {
  Color? helperColor(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text)).style?.color;

  Color dangerColor(WidgetTester tester) => Theme.of(
    tester.element(find.byType(CaptureScreen)),
  ).extension<AppColors>()!.stateDanger;

  Future<void> bootToCapture(
    WidgetTester tester, {
    CameraServiceFake? camera,
    MeasurementRepository? measurementRepository,
    bool autoTimer = true,
    List<Override> overrides = const <Override>[],
  }) async {
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      cameraService: camera,
      measurementRepository: measurementRepository,
      preferences: <String, Object>{'capture_guide_seen': true},
      overrides: overrides,
    );
    routerOf(tester).go(const CaptureRoute().location);
    // The flow opens on the viewfinder (MI-12 pulses — never settle):
    // pump past the camera-init microtask AND the route transition, in
    // slices that stay short of the auto-capture arming delay.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    // Figma draws the Timer chip off; most flows here run on the 3-2-1.
    if (autoTimer) {
      await tester.tap(find.text('Timer 5s'));
      await tester.pump();
    }
  }

  /// One pose's auto-capture: the searching beat arms the 3-2-1 → capture
  /// fires on completion.
  Future<void> shootPose(WidgetTester tester) async {
    await tester.pump(kCaptureAlignDelay);
    await tester.pump();
    expect(find.bySemanticsLabel('Capturing in 3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Capturing in 2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Capturing in 1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  /// Front + side, then the fake pipeline's simulated latency.
  Future<void> shootBothPosesThroughProcessing(WidgetTester tester) async {
    expect(find.text('Step 1 of 2 · Front Photo'), findsOneWidget);
    await shootPose(tester);
    expect(find.text('Step 1 of 2 · Side Photo'), findsOneWidget);
    await shootPose(tester);
    // The side capture's async take-photo → submit chain, then the
    // fake pipeline's simulated latency (the processing constellation
    // state is pinned by the screen goldens; the pump slices here can
    // land on either side of the 600ms resolve).
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
  }

  group('two-pose sequence (M-10: front → side → processing)', () {
    testWidgets('opens on the front step with the Figma chrome and NO '
        'height step (height on file)', (tester) async {
      await bootToCapture(tester);

      expect(find.byType(CaptureOverlay), findsOneWidget);
      expect(find.text('Body Capture'), findsOneWidget);
      expect(find.text('Help'), findsOneWidget);
      expect(find.text('Step 1 of 2 · Front Photo'), findsOneWidget);
      expect(
        tester.widget<AppStepIndicator>(find.byType(AppStepIndicator)).step,
        1,
      );
      expect(find.text('Fit Your Whole Body in the Outline'), findsOneWidget);
      for (final tip in <String>[
        'Stand 2–3 m away',
        'Arms slightly out',
        'Wear fitted clothes',
        'Use a plain wall',
      ]) {
        expect(find.text(tip), findsOneWidget);
      }
      // Controls: the height on file, the shutter and the Timer chip.
      expect(find.text('Your Height'), findsOneWidget);
      expect(find.bySemanticsLabel('Your Height, 5 ft 6 in'), findsOneWidget);
      expect(find.text('ft'), findsOneWidget);
      expect(find.text('in'), findsOneWidget);
      expect(find.bySemanticsLabel('Take Photo'), findsOneWidget);
      expect(find.text('Timer 5s'), findsOneWidget);
      expect(find.textContaining('Height turns your photos'), findsNothing);
    });

    testWidgets('advances to the side step with the side silhouette hint '
        'after the front capture', (tester) async {
      await bootToCapture(tester);

      await shootPose(tester);

      expect(find.text('Step 1 of 2 · Side Photo'), findsOneWidget);
      expect(
        tester.widget<AppStepIndicator>(find.byType(AppStepIndicator)).step,
        1,
      );
      expect(find.text('Arms at your sides'), findsOneWidget);
      expect(find.text('Turn your right side to the camera'), findsOneWidget);
      expect(find.text('Fit Your Whole Body in the Outline'), findsNothing);
    });

    testWidgets('countdown → countdown → processing → results with §4 '
        'confidences, save lands in the vault', (tester) async {
      await bootToCapture(tester);
      await shootBothPosesThroughProcessing(tester);

      // Results: the FULL women template (A-10b — a scan maps every
      // field; kScanResultsCm at the entered 168 cm, both units on every
      // row) with the Verify chip on the 0.68 waist.
      expect(find.byType(MeasurementsView), findsOneWidget);
      expect(find.text('Your Measurements'), findsOneWidget);
      expect(find.text('From Your 2 Photos'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      expect(
        tester.widget<MeasurementsView>(find.byType(MeasurementsView)).entries,
        hasLength(18),
      );
      expect(find.text('16.8 in'), findsOneWidget); // shoulder 42.7 cm
      expect(find.text('42.7 cm'), findsNothing);
      expect(find.text('1 Field to Verify'), findsOneWidget);

      // The in and cm switch changes every row; the Women and Men switch
      // reads the photos again with the men's field set.
      await tester.tap(find.text('cm'));
      await tester.pump();
      expect(find.text('42.7 cm'), findsOneWidget);
      await tester.tap(find.text('in'));
      await tester.pump();

      await tester.tap(find.text('Save to Vault'));
      await tester.pumpAndSettle();

      // C7 lists the saved session on arrival.
      expect(find.byType(VaultScreen), findsOneWidget);
      expect(find.text('Measured Today'), findsOneWidget);
      expect(find.text('16.8 in'), findsOneWidget);
    });

    testWidgets('the Women and Men switch reads the photos again with the '
        "men's field set", (tester) async {
      await bootToCapture(tester);
      await shootBothPosesThroughProcessing(tester);
      expect(
        tester.widget<MeasurementsView>(find.byType(MeasurementsView)).entries,
        hasLength(18),
      );

      await tester.tap(find.text('Men'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();

      final view = tester.widget<MeasurementsView>(
        find.byType(MeasurementsView),
      );
      expect(view.entries, hasLength(14));
      expect(view.template, MeasurementTemplate.men);
    });

    testWidgets('retake from results discards and restarts at the front '
        'step', (tester) async {
      await bootToCapture(tester);
      await shootBothPosesThroughProcessing(tester);

      await tester.scrollUntilVisible(
        find.text('Retake Photos'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Retake Photos'));
      await tester.pump();
      await tester.tap(find.text('Retake Photos'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(CaptureOverlay), findsOneWidget);
      expect(find.byType(MeasurementsView), findsNothing);
      expect(find.text('Step 1 of 2 · Front Photo'), findsOneWidget);

      // The auto-capture re-arms for the next shot.
      await tester.pump(kCaptureAlignDelay);
      await tester.pump();
      expect(find.bySemanticsLabel('Capturing in 3'), findsOneWidget);
    });
  });

  group('height step (flows/vault.md §1 — only when not on file)', () {
    testWidgets('interposes after Pose 2 for a user with no vault height, '
        'gates 100–230, then submits', (tester) async {
      await bootToCapture(
        tester,
        measurementRepository: MeasurementRepositoryFake(
          bundle: _NoVaultSeedBundle(),
          processingDelay: Duration.zero,
        ),
      );

      await shootPose(tester);
      await shootPose(tester);

      // The height step (canvas 530:4) — no stored height to prefill.
      expect(find.text('Your Height'), findsOneWidget);
      expect(find.textContaining('Pose'), findsNothing);
      expect(find.textContaining('Step'), findsNothing);

      // Entry is feet and inches where the phone region quotes them (C68):
      // 2 ft 6 in = 76.2 cm, under the canonical 100 cm floor — the helper
      // line turns danger and names the band in the active unit.
      await enterHeight(tester, feet: '2', inches: '6');
      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(
        helperColor(tester, 'Enter a height from 3 ft 3 in to 7 ft 7 in.'),
        dangerColor(tester),
      );

      // 5 ft 7 in = 170.2 cm — inside the band; the submit proceeds.
      await enterHeight(tester, feet: '5', inches: '7');
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(MeasurementsView), findsOneWidget);
    });

    testWidgets('a wait that ran out says so, and Continue reads the same '
        'session, whose result landed late', (tester) async {
      final repository = _LateResultRepository();
      await bootToCapture(tester, measurementRepository: repository);
      await shootBothPosesThroughProcessing(tester);

      expect(find.text('Your Height'), findsOneWidget);
      expect(
        find.text(
          'Your photos are still being measured. Continue to check again.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(MeasurementsView), findsOneWidget);
      expect(repository.submits, 1);
      expect(repository.resumed, <String>['s-late']);
    });

    testWidgets('a fit that failed says so, and Continue sends both photos '
        'again', (tester) async {
      final repository = _FailedFitRepository();
      await bootToCapture(tester, measurementRepository: repository);
      await shootBothPosesThroughProcessing(tester);

      expect(
        find.text(
          'We couldn’t measure your photos. Continue to send them again.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(MeasurementsView), findsOneWidget);
      expect(repository.submits, 2);
    });

    testWidgets('weight is optional: empty says less accurate on the result, '
        'a given weight does not', (tester) async {
      Future<void> run(String? kg) async {
        await bootToCapture(
          tester,
          overrides: <Override>[deviceRegionProvider.overrideWithValue('FR')],
          measurementRepository: MeasurementRepositoryFake(
            bundle: _NoVaultSeedBundle(),
            processingDelay: Duration.zero,
          ),
        );
        await shootPose(tester);
        await shootPose(tester);
        expect(find.text('Weight (Optional)'), findsOneWidget);
        await tester.enterText(heightBox('Height, centimetres'), '173');
        if (kg != null) {
          await tester.enterText(
            find.descendant(
              of: find.byType(WeightField),
              matching: find.byType(TextField),
            ),
            kg,
          );
        }
        await tester.tap(find.text('Continue'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(MeasurementsView), findsOneWidget);
      }

      await run(null);
      await tester.scrollUntilVisible(
        find.text('Less accurate without weight'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Less accurate without weight'), findsOneWidget);
    });

    testWidgets('a given weight leaves the result without the note', (
      tester,
    ) async {
      await bootToCapture(
        tester,
        overrides: <Override>[deviceRegionProvider.overrideWithValue('FR')],
        measurementRepository: MeasurementRepositoryFake(
          bundle: _NoVaultSeedBundle(),
          processingDelay: Duration.zero,
        ),
      );
      await shootPose(tester);
      await shootPose(tester);
      await tester.enterText(heightBox('Height, centimetres'), '173');
      await tester.enterText(
        find.descendant(
          of: find.byType(WeightField),
          matching: find.byType(TextField),
        ),
        '68',
      );
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(MeasurementsView), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -2000));
      await tester.pump();
      expect(find.text('Less accurate without weight'), findsNothing);
    });

    testWidgets('a centimetre region starts on one cm box and submits', (
      tester,
    ) async {
      await bootToCapture(
        tester,
        overrides: <Override>[deviceRegionProvider.overrideWithValue('FR')],
        measurementRepository: MeasurementRepositoryFake(
          bundle: _NoVaultSeedBundle(),
          processingDelay: Duration.zero,
        ),
      );
      await shootPose(tester);
      await shootPose(tester);

      expect(heightBox('Height, feet'), findsNothing);
      expect(heightBox('Height, centimetres'), findsOneWidget);
      expect(find.text('Enter a height from 100 to 230 cm.'), findsOneWidget);

      await tester.enterText(heightBox('Height, centimetres'), '76');
      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(
        helperColor(tester, 'Enter a height from 100 to 230 cm.'),
        dangerColor(tester),
      );

      await tester.enterText(heightBox('Height, centimetres'), '173');
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(MeasurementsView), findsOneWidget);
    });

    testWidgets('the Unit Switch starts on feet and inches, flips to cm and '
        'keeps the value, and remembers the pick', (tester) async {
      await bootToCapture(
        tester,
        measurementRepository: MeasurementRepositoryFake(
          bundle: _NoVaultSeedBundle(),
          processingDelay: Duration.zero,
        ),
      );
      await shootPose(tester);
      await shootPose(tester);

      expect(heightBox('Height, feet'), findsOneWidget);
      expect(heightBox('Height, centimetres'), findsNothing);
      await enterHeight(tester, feet: '5', inches: '8');

      await tester.tap(find.text('cm'));
      await tester.pumpAndSettle();
      expect(heightBox('Height, feet'), findsNothing);
      expect(heightBoxText(tester, 'Height, centimetres'), '172.7');
      expect(find.text('Enter a height from 100 to 230 cm.'), findsOneWidget);

      await tester.enterText(heightBox('Height, centimetres'), '168');
      await tester.pump();
      await tester.tap(find.text('ft in'));
      await tester.pumpAndSettle();
      expect(heightBoxText(tester, 'Height, feet'), '5');
      expect(heightBoxText(tester, 'Height, inches'), '6');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('height_unit'), 'ftIn');
    });
  });

  group('capture controls (shutter, Timer chip, Help, height field)', () {
    testWidgets('opens as Figma draws it: Timer off, the guide pill and the '
        'Ready Chip together', (tester) async {
      await bootToCapture(tester, autoTimer: false);

      await tester.pump(kCaptureAlignDelay * 2);
      expect(find.bySemanticsLabel('Capturing in 3'), findsNothing);
      expect(find.text('Ready to Capture'), findsOneWidget);
      expect(find.text('Fit Your Whole Body in the Outline'), findsOneWidget);
    });

    testWidgets('the Timer chip is on and the 3-2-1 arms by itself after '
        'the searching beat', (tester) async {
      await bootToCapture(tester);

      expect(find.bySemanticsLabel('Capturing in 3'), findsNothing);
      await tester.pump(kCaptureAlignDelay);
      await tester.pump();
      expect(find.bySemanticsLabel('Capturing in 3'), findsOneWidget);
      // The Ready Chip rides under the ring; the guide pill steps aside.
      expect(find.text('Ready to Capture'), findsOneWidget);
      expect(find.text('Fit Your Whole Body in the Outline'), findsNothing);
    });

    testWidgets('the shutter captures at once, skipping the countdown', (
      tester,
    ) async {
      await bootToCapture(tester);

      await tester.tap(find.bySemanticsLabel('Take Photo'));
      await tester.pump();
      await tester.pump();

      expect(find.text('Step 1 of 2 · Side Photo'), findsOneWidget);
      expect(find.bySemanticsLabel('Capturing in 3'), findsNothing);
    });

    testWidgets('turning the Timer chip off stops the automatic 3-2-1; the '
        'shutter still captures', (tester) async {
      await bootToCapture(tester);

      await tester.tap(find.text('Timer 5s'));
      await tester.pump();
      await tester.pump(kCaptureAlignDelay * 2);
      expect(find.bySemanticsLabel('Capturing in 3'), findsNothing);
      expect(find.text('Step 1 of 2 · Front Photo'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Take Photo'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Step 1 of 2 · Side Photo'), findsOneWidget);
      // The side step stays manual.
      await tester.pump(kCaptureAlignDelay * 2);
      expect(find.bySemanticsLabel('Capturing in 3'), findsNothing);

      // On again: the automatic capture re-arms.
      await tester.tap(find.text('Timer 5s'));
      await tester.pump();
      await tester.pump(kCaptureAlignDelay);
      await tester.pump();
      expect(find.bySemanticsLabel('Capturing in 3'), findsOneWidget);
    });

    testWidgets('Help opens the guide and nothing captures behind it', (
      tester,
    ) async {
      await bootToCapture(tester);

      await tester.tap(find.text('Help'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CaptureGuideScreen), findsOneWidget);

      await tester.pump(kCaptureAlignDelay * 4);
      expect(find.bySemanticsLabel('Capturing in 3'), findsNothing);
      // Finishing the guide from Help returns to the same viewfinder.
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Start Capture'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(CaptureGuideScreen), findsNothing);
      // Finishing pops back to the one live viewfinder; none is stacked.
      expect(find.byType(CaptureScreen, skipOffstage: false), findsOneWidget);
      expect(find.byType(CaptureOverlay), findsOneWidget);
    });

    testWidgets('the slot reads the height in centimetres in a cm region', (
      tester,
    ) async {
      await bootToCapture(
        tester,
        overrides: <Override>[deviceRegionProvider.overrideWithValue('FR')],
      );
      expect(find.bySemanticsLabel('Your Height, 168 cm'), findsOneWidget);
      expect(find.text('168'), findsOneWidget);
      expect(find.text('cm'), findsOneWidget);
    });

    testWidgets('the height field opens the sheet and gates 100–230 cm', (
      tester,
    ) async {
      await bootToCapture(tester);

      await tester.tap(find.bySemanticsLabel('Your Height, 5 ft 6 in'));
      await tester.pumpAndSettle();
      expect(find.text('Save Height'), findsOneWidget);

      await enterHeight(tester, feet: '2', inches: '6');
      await tester.tap(find.text('Save Height'));
      await tester.pump();
      expect(find.text('Save Height'), findsOneWidget);
      expect(
        helperColor(tester, 'Enter a height from 3 ft 3 in to 7 ft 7 in.'),
        dangerColor(tester),
      );

      await enterHeight(tester, feet: '5', inches: '10');
      await tester.tap(find.text('Save Height'));
      await tester.pumpAndSettle();
      expect(find.text('Save Height'), findsNothing);
      expect(find.bySemanticsLabel('Your Height, 5 ft 10 in'), findsOneWidget);
    });

    testWidgets('announces the countdowns, both captures, and the pose '
        'advance', (tester) async {
      final announcements = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            dynamic message,
          ) async {
            if (message case {
              'type': 'announce',
              'data': {'message': final String text},
            }) {
              announcements.add(text);
            }
            return null;
          });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              null,
            ),
      );

      await bootToCapture(tester);
      await shootBothPosesThroughProcessing(tester);

      expect(
        announcements,
        containsAllInOrder(<String>[
          'Hold still — capturing in 3',
          'Photo captured',
          'Front photo captured — now turn your right side to the camera',
          'Hold still — capturing in 3',
          'Photo captured',
        ]),
      );
    });

    testWidgets('the manual-entry escape stays available on a failed photo '
        'check', (tester) async {
      await bootToCapture(
        tester,
        camera: CameraServiceFake(frontSampleId: 'qc_too_far'),
      );
      await shootPose(tester);
      await shootPose(tester);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();

      await tester.tap(find.text('Enter Manually Instead'));
      await tester.pumpAndSettle();

      expect(find.byType(ManualEntryScreen), findsOneWidget);
    });
  });

  group('photos that were not measured: each answer has its own state', () {
    Future<_Refusing> refuseWith(WidgetTester tester, Exception error) async {
      final repository = _Refusing(error);
      await bootToCapture(tester, measurementRepository: repository);
      await shootPose(tester);
      await shootPose(tester);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      return repository;
    }

    testWidgets('an upload pause shows the API sentence and tape entry, never '
        'the height step again', (tester) async {
      const sentence =
          'Several of your uploads were turned away, so uploads are paused '
          'for now. Try again in 42 minutes.';
      await refuseWith(
        tester,
        const CaptureUnavailableException(
          'uploads_paused',
          CaptureProblem.uploadsPaused,
          sentence,
        ),
      );
      expect(find.text('Photo uploads are paused'), findsOneWidget);
      expect(find.text(sentence), findsOneWidget);
      expect(find.text('Try Again'), findsNothing);
      expect(find.text('Continue'), findsNothing);
      await tester.tap(find.text('Enter Manually Instead'));
      await tester.pumpAndSettle();
      expect(find.byType(ManualEntryScreen), findsOneWidget);
    });

    testWidgets('a capture refused for the Privacy switch leads to the switch '
        'and keeps tape entry', (tester) async {
      await refuseWith(
        tester,
        const CaptureUnavailableException(
          'ai_processing_off',
          CaptureProblem.photoProcessingOff,
        ),
      );
      expect(find.text('Photo processing is off'), findsOneWidget);
      expect(find.text('Try Again'), findsNothing);
      expect(find.text('Continue'), findsNothing);
      expect(find.text('Enter Manually Instead'), findsOneWidget);
      await tester.tap(find.text('Open Privacy Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(PrivacySettingsScreen), findsOneWidget);
      expect(
        find.text('Process My Photos to Estimate Measurements'),
        findsOneWidget,
      );
    });

    testWidgets('the Privacy state offers tape entry beside the switch', (
      tester,
    ) async {
      await refuseWith(
        tester,
        const CaptureUnavailableException(
          'ai_processing_off',
          CaptureProblem.photoProcessingOff,
        ),
      );
      await tester.tap(find.text('Enter Manually Instead'));
      await tester.pumpAndSettle();
      expect(find.byType(ManualEntryScreen), findsOneWidget);
    });

    testWidgets('a safety check that never answered offers Try Again, which '
        'sends the same photos', (tester) async {
      final repository = await refuseWith(
        tester,
        const CaptureUnavailableException(
          'moderation_unavailable',
          CaptureProblem.safetyUnavailable,
        ),
      );
      expect(find.text('The safety check isn’t answering'), findsOneWidget);
      expect(find.text('Enter Manually Instead'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await tester.pump();
      await tester.pump();
      expect(repository.calls, 2);
      expect(repository.keys.toSet(), hasLength(1), reason: 'one attempt');
      expect(repository.keys.first, isNotNull);
    });

    testWidgets('a capture limit shows the API sentence and tape entry, never '
        'a connection problem', (tester) async {
      const sentence = 'Daily upload limit reached. Try again in 5 hours.';
      await refuseWith(
        tester,
        const CaptureUnavailableException(
          'rate_limited',
          CaptureProblem.limited,
          sentence,
        ),
      );
      expect(find.text('You’ve reached the photo limit'), findsOneWidget);
      expect(find.text(sentence), findsOneWidget);
      expect(find.text('Try Again'), findsNothing);
      expect(find.textContaining('connection'), findsNothing);
      expect(find.text('Enter Manually Instead'), findsOneWidget);
    });

    testWidgets('a lost connection says so and offers Try Again', (
      tester,
    ) async {
      await refuseWith(
        tester,
        const CaptureUnavailableException('connectionError'),
      );
      expect(find.text('Couldn’t upload your photos'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('photos that uploaded and were not measured say so on the '
        'height step, and Continue sends them with a new key', (tester) async {
      final repository = await refuseWith(
        tester,
        const CaptureUnavailableException(
          'pipeline_error',
          CaptureProblem.measuring,
        ),
      );
      expect(
        find.text(
          'We couldn’t measure your photos. Continue to send them again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Couldn’t upload your photos'), findsNothing);
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump();
      expect(repository.calls, 2);
      // The old key would be answered with the failed session and no ticket.
      expect(repository.keys.toSet(), hasLength(2), reason: 'two attempts');
      expect(repository.keys.last, isNotNull);
    });

    testWidgets('a result that could not be read keeps its session: Try '
        'Again reads it again and sends nothing', (tester) async {
      final repository = await refuseWith(
        tester,
        const CaptureUnavailableException.kept(
          'connectionError',
          's-1',
          CaptureProblem.resultsUnreachable,
        ),
      );
      expect(find.text('Couldn’t get your results'), findsOneWidget);
      expect(find.text('Couldn’t upload your photos'), findsNothing);
      await tester.tap(find.text('Try Again'));
      await tester.pump();
      await tester.pump();
      expect(repository.resumed, <String>['s-1']);
      expect(repository.calls, 1, reason: 'the photos are not sent again');
    });

    testWidgets('an error the API answered names no connection problem', (
      tester,
    ) async {
      await refuseWith(
        tester,
        const CaptureUnavailableException('internal', CaptureProblem.server),
      );
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.textContaining('connection'), findsNothing);
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('a deployment without photo uploads says so', (tester) async {
      await refuseWith(
        tester,
        const CaptureUnavailableException(
          'capability_unavailable',
          CaptureProblem.uploadsOff,
        ),
      );
      expect(find.text('Photo uploads aren’t available yet'), findsOneWidget);
      expect(find.text('Try Again'), findsNothing);
      expect(find.text('Enter Manually Instead'), findsOneWidget);
    });

    testWidgets('while the safety check starts, processing says so', (
      tester,
    ) async {
      final repository = _Starting();
      await bootToCapture(tester, measurementRepository: repository);
      await shootPose(tester);
      await shootPose(tester);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(find.text('Starting the safety check'), findsOneWidget);
      expect(find.text('Measuring…'), findsNothing);
      // The wait the copy names covers the measured starts (52 to 67 s) and
      // the app's own bound (120 s).
      expect(find.textContaining('up to two minutes'), findsOneWidget);
      repository.release.complete();
      await tester.pump(const Duration(milliseconds: 50));
    });
  });

  group('capture is gated on photo uploads like its sibling screens', () {
    testWidgets('without uploads the capture route is the quiet state with '
        'tape entry, and no camera opens', (tester) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        preferences: <String, Object>{'capture_guide_seen': true},
        overrides: <Override>[
          capabilitiesAre(const Capabilities(uploadsImages: false)),
        ],
      );
      routerOf(tester).go(const CaptureRoute().location);
      await tester.pumpAndSettle();
      expect(find.byType(CaptureScreen), findsNothing);
      expect(find.text('Photo uploads aren’t available yet'), findsOneWidget);
      await tester.tap(find.text('Enter Manually Instead'));
      await tester.pumpAndSettle();
      expect(find.byType(ManualEntryScreen), findsOneWidget);
    });
  });

  group('Photo Check (first-failure-only, per pose)', () {
    Future<void> reachPhotoCheck(WidgetTester tester) async {
      await shootPose(tester);
      await shootPose(tester);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
    }

    testWidgets('a failing FRONT frame shows one Fix row, the side photo '
        'unchecked, and retake re-enters the front step', (tester) async {
      await bootToCapture(
        tester,
        camera: CameraServiceFake(frontSampleId: 'qc_no_body'),
      );
      await reachPhotoCheck(tester);

      expect(find.byType(PhotoCheckView), findsOneWidget);
      expect(find.text('Step 2 of 2 · Quality Check'), findsOneWidget);
      expect(find.textContaining('Pose'), findsNothing);
      expect(find.text('One Small Fix Needed'), findsOneWidget);
      expect(find.text('We can’t see you in the photo'), findsOneWidget);
      expect(
        find.text('Make sure your whole body is visible.'),
        findsOneWidget,
      );
      expect(find.text('1 Check to Fix'), findsOneWidget);
      expect(find.text('Not Checked Yet'), findsOneWidget);
      // Nothing passed: only the one failing check is listed.
      expect(find.text('Even light, no harsh shadows'), findsNothing);
      expect(find.text('Continue Anyway'), findsNothing);

      await tester.tap(find.text('Retake Front Photo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(PhotoCheckView), findsNothing);
      expect(find.text('Step 1 of 2 · Front Photo'), findsOneWidget);
      expect(find.text('Fit Your Whole Body in the Outline'), findsOneWidget);
    });

    testWidgets('a failing SIDE frame lists the passed checks and the arms '
        'fix, and retake re-enters the side step — the front is never '
        're-shot', (tester) async {
      final camera = CameraServiceFake(sideSampleId: 'qc_side_arms_position');
      await bootToCapture(tester, camera: camera);
      await reachPhotoCheck(tester);

      expect(find.text('One Small Fix Needed'), findsOneWidget);
      expect(
        find.text(
          'Your front photo is perfect. Retake the side photo so we can '
          'read your waist line.',
        ),
        findsOneWidget,
      );
      expect(find.text('All Checks Passed'), findsOneWidget);
      expect(find.text('1 Check to Fix'), findsOneWidget);
      expect(find.text('What We Checked'), findsOneWidget);
      expect(find.text('Whole body in frame'), findsOneWidget);
      expect(find.text('Even light, no harsh shadows'), findsOneWidget);
      expect(find.text('Plain background'), findsOneWidget);
      expect(find.text('Arms are hiding your waist line'), findsOneWidget);
      expect(
        find.text(
          'Keep arms straight down at your sides, then retake the side '
          'photo.',
        ),
        findsOneWidget,
      );
      expect(find.text('Side photo'), findsOneWidget);

      // Fix the side scenario, then retake: the flow re-enters the side
      // step — never the front.
      camera.sideSampleId = 'pass_side';
      await tester.tap(find.text('Retake Side Photo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Step 1 of 2 · Side Photo'), findsOneWidget);
      expect(find.text('Step 1 of 2 · Front Photo'), findsNothing);

      // One side shot later the session resolves — the kept front frame
      // rides the resubmit.
      await shootPose(tester);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.byType(MeasurementsView), findsOneWidget);
    });

    testWidgets('a not_side_profile failure is a side fix with the '
        'guidance line', (tester) async {
      await bootToCapture(
        tester,
        camera: CameraServiceFake(sideSampleId: 'qc_not_side_profile'),
      );
      await reachPhotoCheck(tester);

      expect(find.text('You aren’t turned side-on'), findsOneWidget);
      expect(find.text('Turn your right side to the camera.'), findsOneWidget);
      expect(find.text('Retake Side Photo'), findsOneWidget);
    });

    testWidgets('a not_measurable refusal fails both photos and retake '
        're-enters the front step — both photos are shot again', (
      tester,
    ) async {
      final camera = CameraServiceFake(frontSampleId: 'qc_not_measurable');
      await bootToCapture(tester, camera: camera);
      await reachPhotoCheck(tester);

      expect(find.text('Two Photos Need a Retake'), findsOneWidget);
      expect(find.text('1 Check to Fix'), findsNWidgets(2));
      expect(find.text('We couldn’t read your measurements'), findsOneWidget);
      expect(find.text('Both photos'), findsOneWidget);

      // Fix the front scenario, then retake: the refusal was about both
      // photos, so the flow restarts at the front and asks for the side
      // again.
      camera.frontSampleId = 'pass_frontal';
      await tester.tap(find.text('Retake Both Photos'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Step 1 of 2 · Front Photo'), findsOneWidget);

      await shootPose(tester);
      expect(find.text('Step 1 of 2 · Side Photo'), findsOneWidget);
      await shootPose(tester);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.byType(MeasurementsView), findsOneWidget);
    });

    testWidgets('the front arms_position failure asks for clearance, not '
        'the side wording', (tester) async {
      await bootToCapture(
        tester,
        camera: CameraServiceFake(frontSampleId: 'qc_arms_position'),
      );
      await reachPhotoCheck(tester);

      expect(find.text('Arms are too close to your body'), findsOneWidget);
      expect(
        find.text('Keep arms slightly away from your body.'),
        findsOneWidget,
      );
      expect(find.text('Arms are hiding your waist line'), findsNothing);
    });

    testWidgets('a multi-fault frame surfaces only the FIRST table failure', (
      tester,
    ) async {
      await bootToCapture(
        tester,
        camera: CameraServiceFake(frontSampleId: 'multi_fault'),
      );
      await reachPhotoCheck(tester);

      // poor_lighting precedes blurry and too_far in the table; it is the
      // even-light check that turns into the Fix row.
      expect(find.text('The light is too harsh or dim'), findsOneWidget);
      expect(
        find.text('Find better lighting — avoid strong backlight.'),
        findsOneWidget,
      );
      expect(find.text('The photo is blurry'), findsNothing);
      expect(find.text('You are too far from the camera'), findsNothing);
    });
  });

  group('camera permission denied (flows/vault.md §1 edge case)', () {
    testWidgets('renders the explainer EmptyState with the manual fallback', (
      tester,
    ) async {
      await bootToCapture(
        tester,
        camera: CameraServiceFake(permissionDenied: true),
        autoTimer: false,
      );
      await tester.pumpAndSettle();

      expect(find.text('Camera access is off'), findsOneWidget);
      expect(
        find.text('Enable it in Settings to measure automatically.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Enter manually instead'));
      await tester.pumpAndSettle();
      expect(find.byType(ManualEntryScreen), findsOneWidget);
    });
  });

  group('dev QC selector (the documented §10 dev seam)', () {
    testWidgets('lists both pose groups and swaps the fake camera scenario '
        'per pose', (tester) async {
      // Tall surface: both pose groups render without scrolling.
      tester.view.physicalSize = const Size(390, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final camera = CameraServiceFake();
      await bootToCapture(tester, camera: camera);

      await tester.tap(find.bySemanticsLabel('QC scenario'));
      await tester.pumpAndSettle();
      expect(find.text('Pose 1 — front'), findsOneWidget);
      expect(find.text('Pose 2 — side'), findsOneWidget);
      expect(find.text('Pass — frontal, well lit'), findsOneWidget);

      await tester.tap(find.text('QC fail — two bodies in frame'));
      await tester.pumpAndSettle();
      expect(camera.frontSampleId, 'qc_multiple_bodies');
      expect(camera.sideSampleId, 'pass_side');
      expect(find.byType(CaptureScreen), findsOneWidget);

      // The side group drives the SIDE pose's sample.
      await tester.tap(find.bySemanticsLabel('QC scenario'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('QC fail — arms not relaxed (clearance 8% > 5%)'),
      );
      await tester.pumpAndSettle();
      expect(camera.sideSampleId, 'qc_side_arms_position');
      expect(camera.frontSampleId, 'qc_multiple_bodies');
    });
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await bootToCapture(tester);
    await expectContentClearOfTopInsets(tester);
  });
}

/// Serves every dev seed EXCEPT the vault sessions — the no-height-on-file
/// user (first capture ever): the catalog still resolves so QC scenarios
/// evaluate by rule.
/// The phone stopped waiting before the fit ended (the session is kept), and
/// the result was there when the capture read the session again.
class _LateResultRepository extends MeasurementRepositoryFake {
  _LateResultRepository() : super(processingDelay: Duration.zero);

  int submits = 0;
  final List<String> resumed = <String>[];
  late Future<MeasurementSession> Function() _result;

  @override
  Future<MeasurementSession> submitCapture({
    required CapturePhoto front,
    required CapturePhoto side,
    required double userHeightCm,
    required MeasurementTemplate template,
    double? userWeightKg,
    void Function()? onSafetyCheckStarting,
    String? idempotencyKey,
  }) async {
    submits++;
    _result = () => super.submitCapture(
      front: front,
      side: side,
      userHeightCm: userHeightCm,
      userWeightKg: userWeightKg,
      template: template,
    );
    throw const CaptureUnavailableException.kept('timeout', 's-late');
  }

  @override
  Future<MeasurementSession> resumeCapture(String sessionId) {
    resumed.add(sessionId);
    return _result();
  }
}

/// The first fit failed (`pipeline_error`); the photos sent again measure.
class _FailedFitRepository extends MeasurementRepositoryFake {
  _FailedFitRepository() : super(processingDelay: Duration.zero);

  int submits = 0;

  @override
  Future<MeasurementSession> submitCapture({
    required CapturePhoto front,
    required CapturePhoto side,
    required double userHeightCm,
    required MeasurementTemplate template,
    double? userWeightKg,
    void Function()? onSafetyCheckStarting,
    String? idempotencyKey,
  }) {
    if (submits++ == 0) {
      throw const CaptureUnavailableException(
        'pipeline_error',
        CaptureProblem.measuring,
      );
    }
    return super.submitCapture(
      front: front,
      side: side,
      userHeightCm: userHeightCm,
      userWeightKg: userWeightKg,
      template: template,
    );
  }
}

class _NoVaultSeedBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) {
    if (key.endsWith('vault_sessions.json')) {
      throw FlutterError('Unable to load asset: $key');
    }
    return rootBundle.load(key);
  }
}

/// Refuses every capture with [error], counting the sends and their keys.
class _Refusing extends MeasurementRepositoryFake {
  _Refusing(this.error);

  final Exception error;
  int calls = 0;
  final List<String?> keys = <String?>[];
  final List<String> resumed = <String>[];

  /// A kept session is read again and is still unreadable.
  @override
  Future<MeasurementSession> resumeCapture(String sessionId) async {
    resumed.add(sessionId);
    throw error;
  }

  @override
  Future<MeasurementSession> submitCapture({
    required CapturePhoto front,
    required CapturePhoto side,
    required double userHeightCm,
    required MeasurementTemplate template,
    double? userWeightKg,
    void Function()? onSafetyCheckStarting,
    String? idempotencyKey,
  }) async {
    calls++;
    keys.add(idempotencyKey);
    throw error;
  }
}

/// Reports the safety check starting, then waits until released.
class _Starting extends MeasurementRepositoryFake {
  final release = Completer<void>();

  @override
  Future<MeasurementSession> submitCapture({
    required CapturePhoto front,
    required CapturePhoto side,
    required double userHeightCm,
    required MeasurementTemplate template,
    double? userWeightKg,
    void Function()? onSafetyCheckStarting,
    String? idempotencyKey,
  }) async {
    onSafetyCheckStarting?.call();
    await release.future;
    throw const CaptureUnavailableException('timeout');
  }
}
