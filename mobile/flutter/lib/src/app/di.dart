import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:apparule/src/features/auth/data/app_integrity_platform.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository_api.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/media_picker_service_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/notification_repository_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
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
/// role (the feed/orders wave's seams). [fakeAuth] false leaves
/// [authRepositoryProvider] to the caller (prod's real auth override).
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
  bool fakeAuth = true,
}) => <Override>[
  persistenceServiceProvider.overrideWith(
    (ref) => persistenceService ?? PersistenceService(),
  ),
  if (fakeAuth)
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

/// The real auth override (§9): the API's Google SSO handoff in a
/// browser tab, the session token at rest via the persistence seam and
/// sent as a Bearer by the shared [apiClientProvider]. The emailed-code
/// request carries the device check ([platformAppIntegrity]: Play
/// Integrity on Android, App Attest on iPhone); the fake set sends none,
/// like web's TEST_MODE. The prod entrypoint wires it through
/// [prodOverrides]; dev stays on the fake set.
Override apiAuthRepositoryOverride() => authRepositoryProvider.overrideWith(
  (ref) {
    final dio = ref.watch(apiClientProvider);
    return AuthRepositoryApi(
      dio: dio,
      persistenceService: ref.watch(persistenceServiceProvider),
      integrity: platformAppIntegrity(dio),
    );
  },
);

/// What the prod entrypoint runs on: the fake set with the real camera
/// and photo picker passed in, and the real auth repository in place of
/// the fake one (a provider is overridden once per container).
/// `*Remote` repositories follow with the API wave the same way.
List<Override> prodOverrides({
  CameraService? cameraService,
  MediaPickerService? mediaPickerService,
}) => <Override>[
  ...fakeRepositoryOverrides(
    cameraService: cameraService,
    mediaPickerService: mediaPickerService,
    fakeAuth: false,
  ),
  apiAuthRepositoryOverride(),
];
