import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/data/push_notification_service.dart';
import 'package:apparule/src/core/data/push_notification_service_fake.dart';
import 'package:apparule/src/core/data/push_notification_service_fcm.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository_api.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_remote.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/media_picker_service_fake.dart';
import 'package:apparule/src/features/feed/data/media_picker_service_live.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_remote.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service_live.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_remote.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_remote.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/notification_repository_fake.dart';
import 'package:apparule/src/features/profile/data/notification_repository_remote.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository_remote.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fakeRepositoryOverrides wires all fakes', () {
    final container = ProviderContainer(
      overrides: fakeRepositoryOverrides(),
    );
    addTearDown(container.dispose);

    expect(
      container.read(authRepositoryProvider),
      isA<AuthRepositoryFake>(),
    );
    expect(
      container.read(measurementRepositoryProvider),
      isA<MeasurementRepositoryFake>(),
    );
    expect(
      container.read(postRepositoryProvider),
      isA<PostRepositoryFake>(),
    );
    expect(
      container.read(orderRepositoryProvider),
      isA<OrderRepositoryFake>(),
    );
    expect(
      container.read(earningsRepositoryProvider),
      isA<EarningsRepositoryFake>(),
    );
    expect(
      container.read(profileRepositoryProvider),
      isA<ProfileRepositoryFake>(),
    );
    expect(
      container.read(notificationRepositoryProvider),
      isA<NotificationRepositoryFake>(),
    );
    expect(
      container.read(cameraServiceProvider),
      isA<CameraServiceFake>(),
    );
    expect(
      container.read(mediaPickerServiceProvider),
      isA<MediaPickerServiceFake>(),
    );
    expect(
      container.read(pushNotificationServiceProvider),
      isA<PushNotificationServiceFake>(),
    );
  });

  test('prodRepositoryOverrides wires all remote repositories', () {
    final container = ProviderContainer(
      overrides: prodRepositoryOverrides(),
    );
    addTearDown(container.dispose);

    expect(
      container.read(authRepositoryProvider),
      isA<AuthRepositoryApi>(),
    );
    expect(
      container.read(measurementRepositoryProvider),
      isA<MeasurementRepositoryRemote>(),
    );
    expect(
      container.read(postRepositoryProvider),
      isA<PostRepositoryRemote>(),
    );
    expect(
      container.read(orderRepositoryProvider),
      isA<OrderRepositoryRemote>(),
    );
    expect(
      container.read(earningsRepositoryProvider),
      isA<EarningsRepositoryRemote>(),
    );
    expect(
      container.read(profileRepositoryProvider),
      isA<ProfileRepositoryRemote>(),
    );
    expect(
      container.read(notificationRepositoryProvider),
      isA<NotificationRepositoryRemote>(),
    );
    expect(
      container.read(cameraServiceProvider),
      isA<CameraServiceLive>(),
    );
    expect(
      container.read(mediaPickerServiceProvider),
      isA<MediaPickerServiceLive>(),
    );
    expect(
      container.read(pushNotificationServiceProvider),
      isA<PushNotificationServiceFcm>(),
    );
  });
}
