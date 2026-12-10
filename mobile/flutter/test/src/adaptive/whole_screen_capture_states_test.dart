import 'dart:async';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import '../../helpers/capabilities_override.dart';
import 'adaptive_helpers.dart';
import 'whole_screen.dart';

/// C84 for every state a capture can end in before it is measured: the
/// safety refusal of either photo, the safety check starting, not answering,
/// a pause, a limit, a lost connection, a failed measuring, a result that
/// could not be read, an error the API answered, and capture where photo
/// uploads are off. Each fills the iPad window in portrait and landscape (no
/// blank band wider than the page margin), and each is drawn in the capture
/// family's shell: the Body Capture header on the Ground.
const String _refusal =
    'This photo can’t be used for measuring. It may show nudity, violence '
    'or hateful symbols. Retake it in fitted clothes.';

class _State {
  const _State(this.name, this.answer, this.expectText, {this.header = true});

  final String name;

  /// What the capture is answered with; null opens the capture route where
  /// photo uploads are off.
  final Exception? answer;
  final String expectText;

  /// The page is the capture family's media state page (the refusal check,
  /// the measuring page and the height step are laid out their own way).
  final bool header;
}

const List<_State> _states = <_State>[
  _State(
    'front refusal',
    CaptureQcException(
      'refused_unsafe',
      pose: CapturePose.front,
      message: _refusal,
    ),
    _refusal,
    header: false,
  ),
  _State(
    'side refusal',
    CaptureQcException(
      'refused_unsafe',
      pose: CapturePose.side,
      message: _refusal,
    ),
    _refusal,
    header: false,
  ),
  _State(
    'safety starting',
    _StartingMarker(),
    'Starting the safety check',
    header: false,
  ),
  _State(
    'safety unavailable',
    CaptureUnavailableException(
      'moderation_unavailable',
      CaptureProblem.safetyUnavailable,
    ),
    'The safety check isn’t answering',
  ),
  _State(
    'uploads paused',
    CaptureUnavailableException(
      'uploads_paused',
      CaptureProblem.uploadsPaused,
      'Several of your uploads were turned away, so uploads are paused for '
          'now. Try again in 42 minutes.',
    ),
    'Photo uploads are paused',
  ),
  _State(
    'photo processing off',
    CaptureUnavailableException(
      'ai_processing_off',
      CaptureProblem.photoProcessingOff,
    ),
    'Photo processing is off',
  ),
  _State(
    'limit reached',
    CaptureUnavailableException(
      'rate_limited',
      CaptureProblem.limited,
      'Daily upload limit reached. Try again in 5 hours.',
    ),
    'You’ve reached the photo limit',
  ),
  _State(
    'lost connection',
    CaptureUnavailableException('connectionError'),
    'Couldn’t upload your photos',
  ),
  _State(
    'not measured',
    CaptureUnavailableException('pipeline_error', CaptureProblem.measuring),
    'We couldn’t measure your photos. Continue to send them again.',
    // The height step again, as a form page with the photo beside it.
    header: false,
  ),
  _State(
    'still measuring',
    CaptureUnavailableException.kept('timeout', 's-1'),
    'Your photos are still being measured. Continue to check again.',
    header: false,
  ),
  _State(
    'results unreachable',
    CaptureUnavailableException.kept(
      'connectionError',
      's-1',
      CaptureProblem.resultsUnreachable,
    ),
    'Couldn’t get your results',
  ),
  _State(
    'server error',
    CaptureUnavailableException('internal', CaptureProblem.server),
    'Something went wrong',
  ),
  _State('uploads off', null, 'Photo uploads aren’t available yet'),
];

Future<void> _reach(WidgetTester tester, _State state) async {
  final answer = state.answer;
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    cameraService: CameraServiceFake(),
    measurementRepository: answer == null ? null : _Answering(answer),
    preferences: <String, Object>{'capture_guide_seen': true},
    overrides: <Override>[
      if (answer == null)
        capabilitiesAre(const Capabilities(uploadsImages: false)),
    ],
  );
  routerOf(tester).go(const CaptureRoute().location);
  if (answer == null) {
    await tester.pumpAndSettle();
    return;
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
  for (var i = 0; i < 2; i++) {
    await tester.tap(find.bySemanticsLabel('Take Photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  for (final window in wholeScreenSizes) {
    group('capture states at ${window.name}', () {
      for (final state in _states) {
        testWidgets('${state.name} fills the window', (tester) async {
          useWindow(tester, window.size);
          await _reach(tester, state);
          expect(find.textContaining(state.expectText), findsWidgets);
          if (state.header) {
            expect(find.text('Body Capture'), findsOneWidget);
            // The state is the media page, not a message centred under the
            // header: the picture runs across the window in portrait and
            // down its left in landscape, the copy at the page margin.
            final media = tester.getRect(
              find.byKey(AdaptiveMediaPage.mediaKey),
            );
            final copy = tester.getRect(find.byKey(AdaptiveMediaPage.copyKey));
            final w = window.size;
            final margin = AdaptiveMetrics.pageMargin(w.width);
            if (w.height > w.width) {
              expect(media.width, closeTo(w.width, 0.5));
              expect(copy.left, closeTo(margin, 0.5));
            } else {
              expect(media.left, 0);
              expect(media.height, closeTo(w.height, 0.5));
              expect(copy.left, greaterThan(media.right));
            }
          }
          if (state.answer is CaptureQcException) {
            // A refusal before the quality check passed nothing.
            expect(find.text('All Checks Passed'), findsNothing);
            expect(find.text('Not Checked Yet'), findsOneWidget);
          }
          await expectWholeScreen(tester, reason: state.name);
          expect(tester.takeException(), isNull);
          _Answering.releaseAll();
          await tester.pump(const Duration(milliseconds: 50));
        });
      }
    });
  }

  group('uploads off is drawn in the capture family shell', () {
    for (final size in <Size>[const Size(390, 844), const Size(744, 1133)]) {
      testWidgets('at ${size.width.round()} it matches the pause state', (
        tester,
      ) async {
        useWindow(tester, size);
        Future<({Color ground, Rect back, Rect title})> shell() async {
          final colors = Theme.of(
            tester.element(find.text('Body Capture')),
          ).extension<AppColors>()!;
          final scaffolds = tester
              .widgetList<Scaffold>(
                find.ancestor(
                  of: find.text('Body Capture'),
                  matching: find.byType(Scaffold),
                ),
              )
              .map((s) => s.backgroundColor)
              .whereType<Color>();
          expect(scaffolds, everyElement(colors.bgGround));
          return (
            ground: scaffolds.first,
            back: tester.getRect(find.bySemanticsLabel('Back').last),
            title: tester.getRect(find.text('Body Capture')),
          );
        }

        await _reach(tester, _states.firstWhere((s) => s.answer == null));
        final off = await shell();
        // A fresh app for the second state (its overrides differ).
        await tester.pumpWidget(const SizedBox());
        await _reach(
          tester,
          _states.firstWhere((s) => s.name == 'uploads paused'),
        );
        final paused = await shell();
        expect(off.ground, paused.ground);
        expect(off.back.left, closeTo(paused.back.left, 0.5));
        expect(off.title.center.dx, closeTo(paused.title.center.dx, 0.5));
        expect(off.title.top, closeTo(paused.title.top, 0.5));
      });
    }
  });
}

/// Stands for the safety check starting: the capture says so and waits.
class _StartingMarker implements Exception {
  const _StartingMarker();
}

/// Answers every capture with [answer]; the starting marker reports the
/// safety check starting and waits until released.
class _Answering extends MeasurementRepositoryFake {
  _Answering(this.answer);

  final Exception answer;

  static final List<Completer<void>> _waits = <Completer<void>>[];

  static void releaseAll() {
    for (final wait in _waits) {
      if (!wait.isCompleted) wait.complete();
    }
    _waits.clear();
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
    if (answer is _StartingMarker) {
      onSafetyCheckStarting?.call();
      final wait = Completer<void>();
      _waits.add(wait);
      await wait.future;
      throw const CaptureUnavailableException('timeout');
    }
    throw answer;
  }
}
