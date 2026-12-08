import 'package:apparule/src/app/push_notification_controller.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/data/push_notification_service.dart';
import 'package:apparule/src/core/data/push_notification_service_fake.dart';
import 'package:apparule/src/core/data/push_notification_service_fcm.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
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
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'di.g.dart';

/// DI = provider overrides per environment (mobile-implementation.md §4):
/// Riverpod's provider graph is the only injection mechanism — no second
/// container. Each entrypoint builds a ProviderScope from these sets.
///
/// The current flavor, overridden by [appFlavorProvider]'s entrypoint
/// override in bootstrap.
@Riverpod(keepAlive: true)
AppFlavor appFlavor(Ref ref) => throw UnimplementedError(
  'appFlavor is overridden by bootstrap() — run a main_<flavor>.dart '
  'entrypoint',
);

/// The `*Fake` repository set — dev runs entirely on these (§6); prod
/// carries them too until the auth/API waves swap in the real
/// implementations (API auth behind `API_URL`, `*Remote` at §1 phase 4).
///
/// [authRepository] lets a test supply a differently seeded auth fake
/// (in-memory, pre-signed-in, throwing). The default fake binds the
/// persistence seam, so both entrypoints run the REAL session lifecycle
/// over mock identity: first-ever
/// launch boots to C1, a sign-in persists across relaunches, sign-out
/// purges it — web TEST_MODE parity.
///
/// [persistenceService] swaps the persistence seam — tests pass an
/// in-memory service (secure storage has no plugin in widget tests);
/// the default is the real service, so entrypoints persist for real.
///
/// [cameraService] swaps the C6 camera seam (§10): the set defaults to
/// `CameraServiceFake` (bundled sample frame — simulators/CI/dev need no
/// hardware); prod passes `CameraServiceLive` for the real viewfinder
/// while its measurements still ride this fake set (a provider must not
/// be overridden twice in one scope, hence the parameter rather than a
/// second override). [mediaPickerService] is the C15 composer's device-
/// picker seam on the same pattern — fake bundled samples here, the
/// real `image_picker` sheet on prod. [measurementRepository] likewise
/// lets tests seed the measurement fake differently (empty vault, zero
/// processing delay);
/// [postRepository]/[orderRepository]/[notificationRepository] let tests
/// pin the fake's clock, empty its bundle, or switch the seeded viewer
/// role (the feed/orders wave's seams).
List<Override> fakeRepositoryOverrides({
  AuthRepository? authRepository,
  PersistenceService? persistenceService,
  CameraService? cameraService,
  MediaPickerService? mediaPickerService,
  MeasurementRepository? measurementRepository,
  PostRepository? postRepository,
  OrderRepository? orderRepository,
  NotificationRepository? notificationRepository,
  ProfileRepository? profileRepository,
  EarningsRepository? earningsRepository,
  PushNotificationService? pushNotificationService,
}) => <Override>[
  persistenceServiceProvider.overrideWith(
    (ref) => persistenceService ?? PersistenceService(),
  ),
  pushNotificationServiceProvider.overrideWith(
    (ref) => pushNotificationService ?? PushNotificationServiceFake(),
  ),
  authRepositoryProvider.overrideWith(
    (ref) =>
        authRepository ??
        AuthRepositoryFake(
          persistenceService: ref.watch(persistenceServiceProvider),
        ),
  ),
  cameraServiceProvider.overrideWith(
    (ref) => cameraService ?? CameraServiceFake(),
  ),
  mediaPickerServiceProvider.overrideWith(
    (ref) => mediaPickerService ?? MediaPickerServiceFake(),
  ),
  postRepositoryProvider.overrideWith(
    // The default fake binds the persistence seam: the viewer's like/save
    // sets and follow list survive a relaunch (D01's restart half —
    // engagement truth stays repository-owned, storage just carries it).
    (ref) =>
        postRepository ??
        PostRepositoryFake(
          persistence: ref.watch(persistenceServiceProvider),
        ),
  ),
  measurementRepositoryProvider.overrideWith(
    (ref) => measurementRepository ?? MeasurementRepositoryFake(),
  ),
  orderRepositoryProvider.overrideWith(
    (ref) => orderRepository ?? OrderRepositoryFake(),
  ),
  notificationRepositoryProvider.overrideWith(
    (ref) => notificationRepository ?? NotificationRepositoryFake(),
  ),
  // [profileRepository]/[earningsRepository] are the profile/earnings
  // wave's seams: tests pin the fake's clock or switch the seeded viewer
  // (`amara.designs` renders the populated C14 canvas story).
  profileRepositoryProvider.overrideWith(
    (ref) => profileRepository ?? ProfileRepositoryFake(),
  ),
  earningsRepositoryProvider.overrideWith(
    (ref) => earningsRepository ?? EarningsRepositoryFake(),
  ),
];

/// The real remote repository set for prod (§1 phase 4 / Issue #367):
/// overrides auth, measurements, posts, orders, earnings, profile and
/// notifications with their real API implementations over [apiClientProvider].
List<Override> prodRepositoryOverrides({
  CameraService? cameraService,
  MediaPickerService? mediaPickerService,
  PushNotificationService? pushNotificationService,
}) => <Override>[
  cameraServiceProvider.overrideWith(
    (ref) => cameraService ?? CameraServiceLive(),
  ),
  mediaPickerServiceProvider.overrideWith(
    (ref) => mediaPickerService ?? MediaPickerServiceLive(),
  ),
  pushNotificationServiceProvider.overrideWith(
    (ref) => pushNotificationService ?? PushNotificationServiceFcm(),
  ),
  apiAuthRepositoryOverride(),
  apiMeasurementRepositoryOverride(),
  apiPostRepositoryOverride(),
  apiOrderRepositoryOverride(),
  apiEarningsRepositoryOverride(),
  apiProfileRepositoryOverride(),
  apiNotificationRepositoryOverride(),
];

/// The real auth override (§9): the API's Google SSO handoff in a
/// browser tab, the session token at rest via the persistence seam and
/// sent as a Bearer by the shared [apiClientProvider]. Also removes the
/// registered FCM device token before sign-out clears the Bearer token
/// (F4-8 / #320).
Override apiAuthRepositoryOverride() => authRepositoryProvider.overrideWith(
  (ref) => AuthRepositoryApi(
    dio: ref.watch(apiClientProvider),
    persistenceService: ref.watch(persistenceServiceProvider),
    onBeforeSignOut: () =>
        ref.read(pushNotificationCoordinatorProvider).unregisterCurrentDevice(),
  ),
);

/// The real measurements repository override (§1 phase 4): fronts the
/// Apparule API sessions and uploads endpoints via [apiClientProvider].
Override apiMeasurementRepositoryOverride() =>
    measurementRepositoryProvider.overrideWith(
      (ref) => MeasurementRepositoryRemote(
        dio: ref.watch(apiClientProvider),
      ),
    );

/// The real posts repository override (§1 phase 4): fronts the
/// Apparule API feed, posts and social endpoints via [apiClientProvider].
Override apiPostRepositoryOverride() => postRepositoryProvider.overrideWith(
  (ref) => PostRepositoryRemote(
    dio: ref.watch(apiClientProvider),
  ),
);

/// The real orders repository override (§1 phase 4): fronts the
/// Apparule API requests and orders endpoints via [apiClientProvider].
Override apiOrderRepositoryOverride() => orderRepositoryProvider.overrideWith(
  (ref) => OrderRepositoryRemote(
    dio: ref.watch(apiClientProvider),
  ),
);

/// The real earnings repository override (§1 phase 4): fronts the
/// Apparule API designer profile, payout account and earnings endpoints
/// via [apiClientProvider].
Override apiEarningsRepositoryOverride() =>
    earningsRepositoryProvider.overrideWith(
      (ref) => EarningsRepositoryRemote(
        dio: ref.watch(apiClientProvider),
      ),
    );

/// The real profile repository override (§1 phase 4): fronts the
/// Apparule API me, consent and account endpoints via [apiClientProvider].
Override apiProfileRepositoryOverride() =>
    profileRepositoryProvider.overrideWith(
      (ref) => ProfileRepositoryRemote(
        dio: ref.watch(apiClientProvider),
      ),
    );

/// The real notifications repository override (§1 phase 4): fronts the
/// Apparule API notifications endpoints via [apiClientProvider].
Override apiNotificationRepositoryOverride() =>
    notificationRepositoryProvider.overrideWith(
      (ref) => NotificationRepositoryRemote(
        dio: ref.watch(apiClientProvider),
      ),
    );
