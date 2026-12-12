import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/capture_facing.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';

/// The measurement capture opens on the back camera so a friend can take the
/// photos, switches to the front one on the flip control, remembers the
/// choice for the session and never mirrors a photo.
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

  Finder toFront() => find.bySemanticsLabel('Switch to front camera');
  Finder toBack() => find.bySemanticsLabel('Switch to back camera');
  Finder mirroredPreview() => find.ancestor(
    of: find.byType(Image),
    matching: find.byWidgetPredicate(
      (widget) => widget is Transform && widget.transform.storage[0] < 0,
    ),
  );

  testWidgets('opens on the back camera with the flip offered', (tester) async {
    final camera = CameraServiceFake();
    await bootToCapture(tester, camera);

    expect(camera.facing, CameraFacing.back);
    expect(toFront(), findsOneWidget);
    expect(mirroredPreview(), findsNothing);
    expect(find.text('Timer 5s'), findsOneWidget);
  });

  testWidgets('the flip toggles between back and front', (tester) async {
    final camera = CameraServiceFake();
    await bootToCapture(tester, camera);

    await tester.tap(toFront());
    await tester.pump();
    await tester.pump();
    expect(camera.facing, CameraFacing.front);
    expect(toBack(), findsOneWidget);
    expect(mirroredPreview(), findsWidgets);

    await tester.tap(toBack());
    await tester.pump();
    await tester.pump();
    expect(camera.facing, CameraFacing.back);
    expect(toFront(), findsOneWidget);
    expect(mirroredPreview(), findsNothing);
  });

  testWidgets('the choice lasts for the session', (tester) async {
    final camera = CameraServiceFake();
    await bootToCapture(tester, camera);
    await tester.tap(toFront());
    await tester.pump();
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(CaptureScreen)),
    );
    expect(container.read(captureFacingProvider), CameraFacing.front);

    routerOf(tester).go(const MeasureRoute().location);
    await tester.pump(const Duration(milliseconds: 600));
    routerOf(tester).go(const CaptureRoute().location);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(camera.facing, CameraFacing.front);
    expect(toBack(), findsOneWidget);
  });

  testWidgets('a device with one camera has no flip control', (tester) async {
    final camera = CameraServiceFake(singleCamera: true);
    await bootToCapture(tester, camera);

    expect(camera.canFlip, isFalse);
    expect(toFront(), findsNothing);
    expect(toBack(), findsNothing);
    expect(find.text('Timer 5s'), findsOneWidget);
  });

  testWidgets('no photo is mirrored on either camera', (tester) async {
    final camera = CameraServiceFake();
    await camera.initialize(facing: CameraFacing.back);
    final back = await camera.takePhoto();
    await camera.flip();
    expect(camera.facing, CameraFacing.front);
    final front = await camera.takePhoto();

    expect(front.bytes, back.bytes);
  });
}
