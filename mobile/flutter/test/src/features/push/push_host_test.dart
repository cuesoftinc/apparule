import 'dart:ui' show Size;

import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/presentation/age_consent_screen.dart';
import 'package:apparule/src/features/orders/presentation/order_detail_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
import 'package:apparule/src/features/push/data/device_repository_fake.dart';
import 'package:apparule/src/features/push/data/push_service.dart';
import 'package:apparule/src/features/push/data/push_service_fake.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/boot_app.dart';

/// Push in the signed-in app: the phone's token reaches the account, a tapped
/// notification opens its screen, and one that started the app does too.
void main() {
  Future<void> boot(
    WidgetTester tester,
    PushServiceFake push,
    DeviceRepositoryFake devices,
  ) {
    // A phone: a wide window lists the activity sheet beside the feed, so the
    // pushed sheet would be the second one on screen.
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      reducedMotion: true,
      pushService: push,
      deviceRepository: devices,
    );
  }

  testWidgets('sign-in registers this phone and a rotated token follows', (
    tester,
  ) async {
    final push = PushServiceFake();
    final devices = DeviceRepositoryFake();

    await boot(tester, push, devices);

    expect(push.permissionAsks, 1);
    expect(devices.registered.keys, <String>['fake-device-token']);

    push.rotateToken('token-2');
    await tester.pumpAndSettle();
    expect(devices.registered.keys, contains('token-2'));
  });

  testWidgets('tapping an order push opens that order (C8)', (tester) async {
    final push = PushServiceFake();
    await boot(tester, push, DeviceRepositoryFake());

    push.tap(<String, String>{
      'kind': 'status_change',
      'notification_id': 'n-1',
      'ref_kind': 'request',
      'ref_id': 'req-apr-1042',
    });
    await tester.pumpAndSettle();

    expect(find.byType(OrderDetailScreen), findsOneWidget);
  });

  testWidgets('a push with no record opens the activity sheet', (tester) async {
    final push = PushServiceFake();
    await boot(tester, push, DeviceRepositoryFake());

    push.tap(<String, String>{'kind': 'like'});
    await tester.pumpAndSettle();

    expect(find.byType(NotificationsScreen), findsOneWidget);
  });

  testWidgets('the notification that started the app opens once signed in', (
    tester,
  ) async {
    final push = PushServiceFake(
      initial: const PushMessage(<String, String>{
        'kind': 'quote',
        'ref_id': 'req-apr-1042',
      }),
    );

    await boot(tester, push, DeviceRepositoryFake());
    await tester.pumpAndSettle();

    expect(find.byType(OrderDetailScreen), findsOneWidget);
  });

  testWidgets('a silent capture result with the app open changes no screen', (
    tester,
  ) async {
    final push = PushServiceFake();
    await boot(tester, push, DeviceRepositoryFake());

    push.arrive(<String, String>{
      'kind': 'capture_result',
      'ref_kind': 'session',
      'ref_id': 's-1',
    });
    await tester.pumpAndSettle();

    expect(find.byType(OrderDetailScreen), findsNothing);
    expect(find.byType(NotificationsScreen), findsNothing);
  });

  testWidgets('the notification prompt waits until the age step is answered', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final push = PushServiceFake();
    await pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      reducedMotion: true,
      pushService: push,
      deviceRepository: DeviceRepositoryFake(),
      preferences: <String, Object>{
        AgeConsentRepositoryFake.doneKeyFor(AuthRepositoryFake.seedSession.uid):
            false,
      },
    );

    expect(find.byType(AgeConsentScreen), findsOneWidget);
    expect(push.permissionAsks, 0);

    await tester.tap(find.text('I am 18 or older'));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(push.permissionAsks, 0);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(push.permissionAsks, 1);
  });
}
