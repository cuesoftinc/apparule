import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/features/measurements/presentation/capture_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';

/// In the dark the readiness pill asks for better light, the shutter is off
/// with the reason as its label, and the timer never starts.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> bootToCapture(
    WidgetTester tester,
    CameraServiceFake camera,
  ) async {
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      cameraService: camera,
      preferences: <String, Object>{'capture_guide_seen': true},
    );
    routerOf(tester).go(const CaptureRoute().location);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> shine(
    WidgetTester tester,
    CameraServiceFake camera,
    double luma,
  ) async {
    camera
      ..shineLight(luma)
      ..shineLight(luma);
    await tester.pump();
    await tester.pump();
  }

  const dark = 'Too dark';
  Finder shutter() => find.bySemanticsLabel('Take Photo');
  Finder darkShutter() => find.bySemanticsLabel(
    'Take Photo. Unavailable because it is too dark. Move to brighter light.',
  );

  CaptureState read(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(CaptureScreen)),
  ).read(captureViewModelProvider);

  testWidgets('well lit: Ready to Capture and a live shutter', (tester) async {
    final camera = CameraServiceFake();
    await bootToCapture(tester, camera);
    await shine(tester, camera, 120);

    expect(find.text('Ready to Capture'), findsOneWidget);
    expect(find.text(dark), findsNothing);
    expect(shutter(), findsOneWidget);
  });

  for (final facing in <String>['back', 'front']) {
    testWidgets('too dark on the $facing camera: pill, off shutter, no timer', (
      tester,
    ) async {
      final camera = CameraServiceFake();
      await bootToCapture(tester, camera);
      if (facing == 'front') {
        await tester.tap(find.bySemanticsLabel('Switch to front camera'));
        await tester.pump();
        await tester.pump();
      }
      await tester.tap(find.text('Timer 5s'));
      await tester.pump();

      await shine(tester, camera, 18);

      expect(find.text(dark), findsOneWidget);
      expect(find.text('Ready to Capture'), findsNothing);
      expect(darkShutter(), findsOneWidget);
      expect(shutter(), findsNothing);

      await tester.tap(darkShutter(), warnIfMissed: false);
      await tester.pump();
      await tester.pump(kCaptureAlignDelay * 2);
      expect(find.text('Step 1 of 2 · Front Photo'), findsOneWidget);
      expect(find.bySemanticsLabel('Capturing in 3'), findsNothing);
      expect(read(tester).countdown, isNull);
    });
  }

  testWidgets('a running 3-2-1 stops when the light drops, and re-arms on '
      'better light', (tester) async {
    final camera = CameraServiceFake();
    await bootToCapture(tester, camera);
    await tester.tap(find.text('Timer 5s'));
    await tester.pump();
    await tester.pump(kCaptureAlignDelay);
    await tester.pump();
    expect(find.bySemanticsLabel('Capturing in 3'), findsOneWidget);

    await shine(tester, camera, 15);
    expect(read(tester).countdown, isNull);
    expect(find.text(dark), findsOneWidget);

    await shine(tester, camera, 110);
    expect(find.text(dark), findsNothing);
    await tester.pump(kCaptureAlignDelay);
    await tester.pump();
    expect(find.bySemanticsLabel('Capturing in 3'), findsOneWidget);
  });

  testWidgets('flipping to the other camera judges its light afresh', (
    tester,
  ) async {
    final camera = CameraServiceFake();
    await bootToCapture(tester, camera);
    await shine(tester, camera, 15);
    expect(find.text(dark), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Switch to front camera'));
    await tester.pump();
    await tester.pump();
    expect(find.text(dark), findsNothing);
    expect(shutter(), findsOneWidget);
  });

  testWidgets('no frame yet: not ready, no timer start, shutter off', (
    tester,
  ) async {
    final camera = CameraServiceFake(awaitsFirstReading: true);
    await bootToCapture(tester, camera);

    expect(find.text('Ready to Capture'), findsNothing);
    await tester.tap(find.text('Timer 5s'));
    await tester.pump(const Duration(seconds: 3));
    expect(read(tester).countdown, isNull);

    await shine(tester, camera, 120);
    expect(find.text('Ready to Capture'), findsOneWidget);
    expect(read(tester).awaitingLight, isFalse);
  });
}
