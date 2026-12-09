import 'package:apparule/src/core/ui/adaptive/form_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/capture_overlay.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/features/measurements/presentation/guide_screen.dart';
import 'package:apparule/src/features/measurements/presentation/measurements_view.dart';
import 'package:apparule/src/features/measurements/presentation/photo_check_screen.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// Capture and Measurements on the iPad frames: the full-screen viewfinder
/// (portrait column and landscape panes), the pages after it, and the
/// measurements as a page of the You tab with the rail and the 3D body, each
/// with every tap, scroll, drag, fling and swipe.
class _NoVaultSeedBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) {
    if (key.endsWith('vault_sessions.json')) {
      throw FlutterError('Unable to load asset: $key');
    }
    return rootBundle.load(key);
  }
}

const Size _mini = Size(744, 1133);
const Size _eleven = Size(834, 1194);
const Size _landscape = Size(1133, 744);
const List<Size> _windows = <Size>[_mini, _landscape, _eleven];

/// A widget test on the iPad's platform; the override is lifted before the
/// framework checks its invariants.
void _ipad(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

String _name(Size size) => '${size.width.toInt()}x${size.height.toInt()}';

Future<void> _open(
  WidgetTester tester,
  Size size, {
  CameraServiceFake? camera,
  MeasurementRepository? repository,
}) async {
  useWindow(tester, size);
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 20);
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    cameraService: camera,
    measurementRepository: repository,
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  routerOf(tester).go(const CaptureRoute().location);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

/// The Timer chip is off in Figma; a shutter tap captures at once.
Future<void> _shoot(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Take Photo'));
  await tester.pump();
  await tester.pump();
}

Future<void> _toResults(WidgetTester tester) async {
  await _shoot(tester);
  await _shoot(tester);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump();
}

Future<void> _toPhotoCheck(WidgetTester tester) async {
  await _shoot(tester);
  await _shoot(tester);
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump();
}

Finder get _list => find.descendant(
  of: find.byType(MeasurementsView),
  matching: find.byType(Scrollable),
);

void main() {
  for (final window in _windows) {
    group('Capture at ${_name(window)}', () {
      _ipad('the viewfinder is full screen, laid out as Figma', (tester) async {
        await _open(tester, window);
        expect(find.byType(AppSideRail), findsNothing);
        expect(find.byType(AppTabBar), findsNothing);
        expect(find.text('Body Capture'), findsOneWidget);
        final title = tester.getRect(find.text('Body Capture'));
        expect(title.center.dx, closeTo(window.width / 2, 1));

        // The camera keeps its shape (3:4 portrait, 4:3 landscape) centred in
        // the room it has; the step, tips and controls stand beside or
        // under it.
        final margin = AdaptiveMetrics.pageMargin(window.width);
        final card = tester.getRect(find.byType(CaptureOverlay));
        expect(card.left, greaterThanOrEqualTo(margin - 0.5));
        final timer = tester.getRect(find.text('Timer 5s'));
        if (window.height > window.width) {
          expect(timer.right, greaterThan(window.width - margin - 16));
          expect(card.width / card.height, closeTo(3 / 4, 0.01));
          expect(card.center.dx, closeTo(window.width / 2, 1));
          final tips = tester.getRect(find.text('Use a plain wall'));
          expect(tips.top, greaterThan(card.bottom));
        } else {
          expect(card.width / card.height, closeTo(4 / 3, 0.01));
          final pane = AdaptiveMetrics.capturePaneWidth(window.width);
          expect(card.right, lessThanOrEqualTo(window.width - pane + 0.5));
          expect(timer.left, greaterThan(window.width - pane));
          final step = tester.getRect(find.text('Step 1 of 2 · Front Photo'));
          expect(step.left, greaterThan(window.width - pane));
          final tips = tester.getRect(find.text('Stand 2–3 m away'));
          expect(tips.left, greaterThan(window.width - pane));
          final shutter = tester.getRect(find.bySemanticsLabel('Take Photo'));
          expect(shutter.left, greaterThan(window.width - pane));
        }
        expect(tester.takeException(), isNull);
      });

      _ipad('taps: shutter, Timer chip, height sheet, Help', (tester) async {
        await _open(tester, window);
        final chip = find.byType(AppChip);
        expect(tester.widget<AppChip>(chip).selected, isFalse);
        await tester.tap(find.text('Timer 5s'));
        await tester.pump();
        expect(tester.widget<AppChip>(chip).selected, isTrue);
        await tester.tap(find.text('Timer 5s'));
        await tester.pump();
        expect(tester.widget<AppChip>(chip).selected, isFalse);

        await tester.tap(
          find.bySemanticsLabel(RegExp('^Your Height, 5 ft 6 in')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Save Height'), findsOneWidget);
        // The card is a centred card on the window: a drag on it stays on it,
        // a tap on the scrim closes it.
        final card = tester.getCenter(find.byType(Sheet));
        expect(card.dx, closeTo(window.width / 2, 1));
        await tester.drag(find.text('Save Height'), const Offset(0, 300));
        await tester.pump();
        expect(find.text('Save Height'), findsOneWidget);
        await tester.tapAt(const Offset(6, 6));
        await tester.pumpAndSettle();
        expect(find.text('Save Height'), findsNothing);

        await tester.tap(find.text('Help'));
        await tester.pumpAndSettle();
        expect(find.byType(CaptureGuideScreen), findsOneWidget);
        // Finishing the guide returns to the one live viewfinder.
        for (var i = 0; i < 4; i++) {
          await tester.tap(find.text('Next'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Start Capture'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(CaptureGuideScreen), findsNothing);
        expect(find.byType(CaptureOverlay), findsOneWidget);

        await _shoot(tester);
        expect(find.text('Step 1 of 2 · Side Photo'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      _ipad('the height page is the photo beside or above the form', (
        tester,
      ) async {
        await _open(
          tester,
          window,
          repository: MeasurementRepositoryFake(
            bundle: _NoVaultSeedBundle(),
            processingDelay: Duration.zero,
          ),
        );
        await _shoot(tester);
        await _shoot(tester);
        expect(find.text('Your Height'), findsOneWidget);
        expect(find.byType(AppSideRail), findsNothing);
        final media = tester.getRect(find.byKey(AdaptiveFormPage.mediaKey));
        if (window.height > window.width) {
          expect(media.width, closeTo(window.width, 0.5));
        } else {
          expect(media.left, 0);
          expect(media.height, closeTo(window.height, 0.5));
        }
        expect(tester.takeException(), isNull);
      });

      _ipad('the photo check fills the window, retake and swipe', (
        tester,
      ) async {
        await _open(
          tester,
          window,
          camera: CameraServiceFake(frontSampleId: 'qc_no_body'),
        );
        await _toPhotoCheck(tester);
        expect(find.byType(PhotoCheckView), findsOneWidget);
        expect(find.byType(AppSideRail), findsNothing);
        // The two photos large: across the width in portrait, the left of
        // the window in landscape.
        final margin = AdaptiveMetrics.pageMargin(window.width);
        final photo = tester.getRect(find.byType(AppPhotoSlot).first);
        expect(photo.left, greaterThanOrEqualTo(margin - 0.5));
        expect(photo.width / photo.height, closeTo(3 / 4, 0.02));
        expect(photo.height, greaterThan(186));
        await tester.drag(
          find.descendant(
            of: find.byType(PhotoCheckView),
            matching: find.byType(Scrollable),
          ),
          const Offset(0, -200),
        );
        await tester.pump();
        await tester.tap(find.text('Retake Front Photo'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Step 1 of 2 · Front Photo'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });

    group('Measurements at ${_name(window)}', () {
      _ipad('the result has the rail, its column or panes, no bar', (
        tester,
      ) async {
        await _open(tester, window);
        await _toResults(tester);
        expect(find.byType(MeasurementsView), findsOneWidget);
        expect(find.byType(AppSideRail), findsOneWidget);
        expect(find.byType(AppTabBar), findsNothing);
        final header = tester.getRect(
          find.descendant(
            of: find.byType(MeasurementsView),
            matching: find.byType(AppHeader),
          ),
        );
        if (window == _landscape) {
          expect(find.text('Your 3D Body'), findsOneWidget);
          expect(find.text('Built from Your 2 Photos'), findsOneWidget);
          expect(find.text('Try Looks on Your Body'), findsNothing);
          final body = tester.getRect(find.text('Your 3D Body'));
          expect(body.center.dx, lessThan(window.width / 2));
          final save = tester.getRect(find.text('Save to Vault'));
          expect(save.center.dx, closeTo((540 + 20 + 1117 - 20) / 2, 1));
        } else {
          expect(find.text('Your 3D Body'), findsNothing);
          expect(find.text('From Your 2 Photos'), findsOneWidget);
          // The list fills the region beside the rail to the page margin.
          final margin = AdaptiveMetrics.pageMargin(window.width);
          expect(header.right, closeTo(window.width - margin + 20, 0.5));
          expect(header.left, closeTo(95 + margin - 20, 0.5));
        }
        expect(tester.takeException(), isNull);
      });

      _ipad('scrolls to the end and back by drag, fling and scroll', (
        tester,
      ) async {
        await _open(tester, window);
        await _toResults(tester);
        final position = tester.state<ScrollableState>(_list.first).position;
        expect(position.pixels, 0);
        await tester.drag(_list.first, const Offset(0, -300));
        await tester.pump();
        expect(position.pixels, greaterThan(0));
        await tester.fling(_list.first, const Offset(0, -600), 1500);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Retake Photos'),
          200,
          scrollable: _list.first,
        );
        expect(find.text('Retake Photos'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.fling(_list.first, const Offset(0, 900), 2500);
        await tester.pumpAndSettle();
        expect(position.pixels, 0);
        // The rail never covers a row.
        final rail = tester.getRect(find.byType(AppSideRail));
        final row = tester.getRect(
          find.descendant(
            of: find.byType(MeasurementsView),
            matching: find.text('Shoulder'),
          ),
        );
        expect(row.left, greaterThan(rail.right));
      });

      _ipad('taps: switches, a row sheet dragged away, the rail', (
        tester,
      ) async {
        await _open(tester, window);
        await _toResults(tester);
        await tester.tap(find.text('cm'));
        await tester.pump();
        expect(find.text('42.7 cm'), findsOneWidget);
        await tester.tap(find.text('in'));
        await tester.pump();
        expect(
          find.descendant(
            of: find.byType(MeasurementsView),
            matching: find.text('16.8 in'),
          ),
          findsOneWidget,
        );

        await tester.tap(
          find.descendant(
            of: find.byType(MeasurementsView),
            matching: find.text('Shoulder'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(Sheet), findsOneWidget);
        await tester.tapAt(const Offset(6, 6));
        await tester.pumpAndSettle();
        expect(find.byType(Sheet), findsNothing);

        if (window == _landscape) {
          // The body beside the results has no rendered views yet, so it
          // draws no Front, Side, Back switch over empty slots.
          expect(find.text('Side'), findsNothing);
          expect(find.text('Back'), findsNothing);
        }
        expect(tester.takeException(), isNull);
      });

      _ipad('Retake discards the scan and the rail goes with it', (
        tester,
      ) async {
        await _open(tester, window);
        await _toResults(tester);
        expect(find.byType(AppSideRail), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Retake Photos'),
          200,
          scrollable: _list.first,
        );
        await tester.ensureVisible(find.text('Retake Photos'));
        await tester.pump();
        await tester.tap(find.text('Retake Photos'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Step 1 of 2 · Front Photo'), findsOneWidget);
        expect(find.byType(AppSideRail), findsNothing);
        expect(tester.takeException(), isNull);
      });

      _ipad('Save to Vault lands on the vault with the rail', (tester) async {
        await _open(tester, window);
        await _toResults(tester);
        await tester.tap(find.text('Save to Vault'));
        await tester.pumpAndSettle();
        expect(find.byType(VaultScreen), findsOneWidget);
        expect(find.byType(AppSideRail), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  }

  _ipad('turning the iPad keeps the result and swaps the body pane', (
    tester,
  ) async {
    await _open(tester, _mini);
    await _toResults(tester);
    expect(find.byType(MeasurementsView), findsOneWidget);
    expect(find.text('Your 3D Body'), findsNothing);

    tester.view.physicalSize = _landscape;
    await tester.pump();
    await tester.pump();
    expect(find.byType(MeasurementsView), findsOneWidget);
    expect(find.text('Your 3D Body'), findsOneWidget);
    expect(find.byType(AppSideRail), findsOneWidget);

    tester.view.physicalSize = _mini;
    await tester.pump();
    await tester.pump();
    expect(find.byType(MeasurementsView), findsOneWidget);
    expect(find.text('Your 3D Body'), findsNothing);
    expect(find.byType(AppSideRail), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  _ipad('a phone keeps the capture and its result as they were', (
    tester,
  ) async {
    await _open(tester, const Size(375, 812));
    expect(find.byType(AppSideRail), findsNothing);
    expect(find.byType(CaptureScreen), findsOneWidget);
    await _toResults(tester);
    expect(find.byType(AppSideRail), findsNothing);
    expect(find.text('Your 3D Body'), findsNothing);
    expect(find.text('From Your 2 Photos'), findsOneWidget);
    expect(find.byType(CaptureScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
