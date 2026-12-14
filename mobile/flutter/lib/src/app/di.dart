import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/data/reference_repository_api.dart';
import 'package:apparule/src/core/data/reference_repository_fake.dart';
import 'package:apparule/src/core/data/upload_gate_warmer.dart';
import 'package:apparule/src/core/media/latest_photo_service.dart';
import 'package:apparule/src/core/media/latest_photo_service_fake.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/sample/viewer_persona_provider.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/ads_repository_api.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/data/iap_store_fake.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_api.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/app_integrity_platform.dart';
import 'package:apparule/src/features/auth/data/auth_providers.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository_api.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/data/native_apple_sign_in.dart';
import 'package:apparule/src/features/body/data/portrait_repository.dart';
import 'package:apparule/src/features/body/data/portrait_repository_fake.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/clients/data/client_book_repository_api.dart';
import 'package:apparule/src/features/clients/data/client_book_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_api.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/data/feed_repository_api.dart';
import 'package:apparule/src/features/feed/data/feed_repository_fake.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/media_picker_service_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_api.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service_fake.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/data/live_repository_api.dart';
import 'package:apparule/src/features/live_events/data/live_repository_fake.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_api.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_api.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/data/models_repository_api.dart';
import 'package:apparule/src/features/models/data/models_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/orders/data/order_repository_api.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/data/press_repository_api.dart';
import 'package:apparule/src/features/press/data/press_repository_fake.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/notification_repository_api.dart';
import 'package:apparule/src/features/profile/data/notification_repository_fake.dart';
import 'package:apparule/src/features/profile/data/notification_repository_states.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository_api.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository_states.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/features/profile/data/roles_repository_api.dart';
import 'package:apparule/src/features/profile/data/roles_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/push/data/device_repository.dart';
import 'package:apparule/src/features/push/data/device_repository_fake.dart';
import 'package:apparule/src/features/push/data/push_registrar.dart';
import 'package:apparule/src/features/push/data/push_service.dart';
import 'package:apparule/src/features/push/data/push_service_fake.dart';
import 'package:apparule/src/features/realtime/data/realtime_client.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/data/reel_repository_api.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reviews/data/review_repository.dart';
import 'package:apparule/src/features/reviews/data/review_repository_api.dart';
import 'package:apparule/src/features/reviews/data/review_repository_fake.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository_api.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/shop/data/shop_repository.dart';
import 'package:apparule/src/features/shop/data/shop_repository_fake.dart';
import 'package:apparule/src/features/sketch/data/sketch_repository.dart';
import 'package:apparule/src/features/sketch/data/sketch_repository_api.dart';
import 'package:apparule/src/features/sketch/data/sketch_repository_fake.dart';
import 'package:apparule/src/features/stories/data/story_proof.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/data/story_repository_api.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_api.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_fake.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository_api.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository_fake.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:dio/dio.dart';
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

/// `--dart-define=SAMPLE_REELS=states` draws the Reels Loading, Error and
/// Empty states on a phone: Reels over the state fake, never the API.
const bool _reelStates = String.fromEnvironment('SAMPLE_REELS') == 'states';

/// Phone pictures of the story states (StoryRepositoryFake.states).
const String _storyStates = String.fromEnvironment('SAMPLE_STORIES');

/// `--dart-define=SAMPLE_MESSAGES=states` draws the Messages Loading, Error,
/// Empty and No Access states on a phone: messaging over the state fake.
const bool _messageStates =
    String.fromEnvironment('SAMPLE_MESSAGES') == 'states';

/// `--dart-define=SAMPLE_SETTINGS=states` draws the Settings and Delete
/// Confirm Loading and Error states on a phone: the account read and the
/// deletion request wait, then fail.
const bool _settingsStates =
    String.fromEnvironment('SAMPLE_SETTINGS') == 'states';

/// `--dart-define=SAMPLE_DISCOVER=states` draws Discover's Loading and Error
/// states on a phone: the live read fails once, then waits.
const bool _discoverStates =
    String.fromEnvironment('SAMPLE_DISCOVER') == 'states';

/// `--dart-define=SAMPLE_NOTIFICATIONS=states` draws the Notifications
/// Loading, Error, Empty and Order Load Error states on a phone, one per
/// visit.
const bool _notificationStates =
    String.fromEnvironment('SAMPLE_NOTIFICATIONS') == 'states';

/// The client every social API repository shares, bound to the signed-in
/// account so each repository rebuilds with it.
Dio _socialDio(Ref ref) {
  ref.watch(apiViewerProvider);
  return ref.watch(apiClientProvider);
}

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
/// [apiAuth] swaps the default auth, profile and notification fakes for the
/// API implementations (the entrypoints pass it when `API_URL` is defined).
/// [apiOrders] and [apiEarnings] do the same for the orders and
/// designer-money repositories.
///
/// [apiSocial] swaps the social fakes (stories, Reels, the feed, messages,
/// live, events, safety, ads and Try On) for the API repositories; with
/// [apiAuth] the countries and exchange rates come from the API too.
///
/// [apiMeasurements] swaps the measurement fake for [MeasurementRepositoryApi]:
/// the vault, the capture upload and its processing, saves and exports.
///
/// [apiPosts] swaps the default post fake for [PostRepositoryApi], which
/// calls the API for feed, explore, posts, likes, saves, follows, comments,
/// reports, the composer publish and the review appeal.
///
/// [persistenceService] swaps the persistence seam — tests pass an
/// in-memory service (secure storage has no plugin in widget tests);
/// the default is the real service, so entrypoints persist for real.
///
/// [broadcastService] is the Go Live encoder seam on the same pattern: the
/// set carries `BroadcastServiceFake` (a sample preview, no hardware); the
/// app passes the HaishinKit broadcaster.
///
/// [cameraService] swaps the C6 camera seam (§10): the set defaults to
/// `CameraServiceFake` (bundled sample frame — simulators/CI/dev need no
/// hardware); prod passes `CameraServiceLive` for the real viewfinder
/// while its measurements still ride this fake set (a provider must not
/// be overridden twice in one scope, hence the parameter rather than a
/// second override). [latestPhotoService] is the story camera's
/// gallery-tile photo seam on the same pattern. [mediaPickerService] is
/// the C15 composer's device-picker seam, likewise: fake bundled samples
/// here, the real `image_picker` sheet on prod. [measurementRepository]
/// likewise lets tests seed the measurement fake differently (empty vault, zero
/// processing delay);
/// [postRepository]/[orderRepository]/[notificationRepository] let tests
/// pin the fake's clock, empty its bundle, or switch the seeded viewer
/// role (the feed/orders wave's seams). [store] is the app store a store
/// build names on the capability and notification reads and the ad checkout
/// (`storeFor`); null everywhere else.
List<Override> fakeRepositoryOverrides({
  AuthRepository? authRepository,
  AgeConsentRepository? ageConsentRepository,
  bool apiAuth = false,
  String? store,
  bool apiPosts = false,
  bool apiOrders = false,
  bool apiEarnings = false,
  bool apiMeasurements = false,
  bool apiSocial = false,
  PersistenceService? persistenceService,
  CameraService? cameraService,
  BroadcastService? broadcastService,
  MediaPickerService? mediaPickerService,
  LatestPhotoService? latestPhotoService,
  MeasurementRepository? measurementRepository,
  PostRepository? postRepository,
  OrderRepository? orderRepository,
  ReviewRepository? reviewRepository,
  NotificationRepository? notificationRepository,
  ProfileRepository? profileRepository,
  RolesRepository? rolesRepository,
  ModelsRepository? modelsRepository,
  PressRepository? pressRepository,
  WholesaleRepository? wholesaleRepository,
  EarningsRepository? earningsRepository,
  StoryRepository? storyRepository,
  ReelRepository? reelRepository,
  FeedRepository? feedRepository,
  ConversationRepository? conversationRepository,
  RealtimeClient? realtimeClient,
  LiveRepository? liveRepository,
  LiveScaleRepository? liveScaleRepository,
  EventRepository? eventRepository,
  AdsRepository? adsRepository,
  IapStore? iapStore,
  SafetyRepository? safetyRepository,
  TryOnRepository? tryOnRepository,
  PortraitRepository? portraitRepository,
  SketchRepository? sketchRepository,
  ClientBookRepository? clientBookRepository,
  ReferenceRepository? referenceRepository,
  ViewerPersona? viewerPersona,
  SignedInViewer? signedInViewer,
  PushService? pushService,
  DeviceRepository? deviceRepository,
}) => <Override>[
  pushServiceProvider.overrideWith((ref) => pushService ?? PushServiceFake()),
  deviceRepositoryProvider.overrideWith(
    (ref) =>
        deviceRepository ??
        (apiAuth
            ? DeviceRepositoryApi(dio: ref.watch(apiClientProvider))
            : DeviceRepositoryFake()),
  ),
  persistenceServiceProvider.overrideWith(
    (ref) => persistenceService ?? PersistenceService(),
  ),
  authRepositoryProvider.overrideWith(
    (ref) =>
        authRepository ??
        (apiAuth
            ? AuthRepositoryApi(
                dio: ref.watch(apiClientProvider),
                persistenceService: ref.watch(persistenceServiceProvider),
                integrity: platformAppIntegrity(ref.watch(apiClientProvider)),
                nativeApple: platformNativeAppleSignIn(),
                beforeSignOut: () => ref.read(pushRegistrarProvider).forget(),
              )
            : AuthRepositoryFake(
                persistenceService: ref.watch(persistenceServiceProvider),
              )),
  ),
  if (apiAuth)
    capabilitiesSourceProvider.overrideWith(
      (ref) =>
          ApiCapabilitiesSource(ref.watch(apiClientProvider), store: store),
    ),
  if (apiAuth)
    authProvidersProvider.overrideWith(
      (ref) => fetchAuthProviders(
        ref.watch(apiClientProvider),
        // ignore: avoid_redundant_argument_values, an unset define hides nothing.
        hidden: const String.fromEnvironment('HIDE_SIGN_IN_PROVIDERS'),
      ),
    ),
  ageConsentRepositoryProvider.overrideWith(
    (ref) =>
        ageConsentRepository ??
        (apiAuth
            ? AgeConsentRepositoryApi(dio: ref.watch(apiClientProvider))
            : AgeConsentRepositoryFake(
                account: () => ref.read(authSessionProvider).value?.uid,
              )),
  ),
  cameraServiceProvider.overrideWith(
    (ref) => cameraService ?? CameraServiceFake(),
  ),
  broadcastServiceProvider.overrideWith(
    (ref) => broadcastService ?? BroadcastServiceFake(),
  ),
  mediaPickerServiceProvider.overrideWith(
    (ref) => mediaPickerService ?? MediaPickerServiceFake(),
  ),
  latestPhotoServiceProvider.overrideWith(
    (ref) => latestPhotoService ?? LatestPhotoServiceFake(),
  ),
  postRepositoryProvider.overrideWith(
    // The default fake binds the persistence seam: the viewer's like/save
    // sets and follow list survive a relaunch (D01's restart half —
    // engagement truth stays repository-owned, storage just carries it).
    (ref) =>
        postRepository ??
        (apiPosts
            ? PostRepositoryApi(dio: ref.watch(apiClientProvider))
            : PostRepositoryFake(
                persistence: ref.watch(persistenceServiceProvider),
              )),
  ),
  measurementRepositoryProvider.overrideWith(
    (ref) =>
        measurementRepository ??
        (apiMeasurements
            ? MeasurementRepositoryApi(
                dio: ref.watch(apiClientProvider),
                captureTarget: () => ref.read(clientTargetProvider)?.clientId,
              )
            : MeasurementRepositoryFake()),
  ),
  clientBookRepositoryProvider.overrideWith(
    (ref) =>
        clientBookRepository ??
        (apiMeasurements
            ? ClientBookRepositoryApi(ref.watch(apiClientProvider))
            : ClientBookRepositoryFake()),
  ),
  reviewRepositoryProvider.overrideWith(
    (ref) =>
        reviewRepository ??
        (apiOrders
            ? ReviewRepositoryApi(dio: ref.watch(apiClientProvider))
            : ReviewRepositoryFake()),
  ),
  orderRepositoryProvider.overrideWith(
    (ref) =>
        orderRepository ??
        (apiOrders
            ? OrderRepositoryApi(dio: ref.watch(apiClientProvider))
            : OrderRepositoryFake()),
  ),
  notificationRepositoryProvider.overrideWith((ref) {
    final inner =
        notificationRepository ??
        (apiAuth
            ? NotificationRepositoryApi(
                dio: ref.watch(apiClientProvider),
                store: store,
              )
            : NotificationRepositoryFake());
    return _notificationStates ? NotificationRepositoryStates() : inner;
  }),
  // [profileRepository]/[earningsRepository] are the profile/earnings
  // wave's seams: tests pin the fake's clock or switch the seeded viewer
  // (`maisonadaora` renders the populated C14 canvas story).
  profileRepositoryProvider.overrideWith((ref) {
    final inner =
        profileRepository ??
        (apiAuth
            ? ProfileRepositoryApi(dio: ref.watch(apiClientProvider))
            : ProfileRepositoryFake(
                viewer: ref.watch(viewerPersonaProvider).username,
              ));
    return _settingsStates ? ProfileRepositoryStates(inner) : inner;
  }),
  rolesRepositoryProvider.overrideWith(
    (ref) =>
        rolesRepository ??
        (apiAuth
            ? RolesRepositoryApi(dio: ref.watch(apiClientProvider))
            : RolesRepositoryFake(
                roles: ref.watch(viewerPersonaProvider).roles,
              )),
  ),
  modelsRepositoryProvider.overrideWith(
    (ref) =>
        modelsRepository ??
        (apiSocial
            ? ModelsRepositoryApi(dio: _socialDio(ref))
            : ModelsRepositoryFake(
                viewer: ref.watch(viewerPersonaProvider).username,
                viewerName: ref.watch(viewerPersonaProvider).person.displayName,
                canBook: () => ref.read(viewerPersonaProvider).isDesigner,
              )),
  ),
  pressRepositoryProvider.overrideWith(
    (ref) =>
        pressRepository ??
        (apiSocial
            ? PressRepositoryApi(dio: _socialDio(ref))
            : PressRepositoryFake(
                viewer: ref.watch(viewerPersonaProvider).username,
                profile: ref.watch(viewerPersonaProvider) == ViewerPersona.press
                    ? const PressProfile(
                        outlet: 'Lagos Style Weekly',
                        outletUrl: 'https://lagosstyleweekly.example',
                        jobTitle: 'Fashion editor',
                        verification: Verification(
                          status: VerificationStatus.verified,
                        ),
                      )
                    : null,
              )),
  ),
  wholesaleRepositoryProvider.overrideWith(
    (ref) =>
        wholesaleRepository ??
        (apiSocial
            ? WholesaleRepositoryApi(dio: _socialDio(ref))
            : WholesaleRepositoryFake(
                profile: ref.watch(viewerPersonaProvider) == ViewerPersona.buyer
                    ? const BuyerProfile(
                        storeName: 'Maison Nova Boutique',
                        city: 'Accra',
                        verification: Verification(
                          status: VerificationStatus.verified,
                        ),
                      )
                    : null,
              )),
  ),
  shopRepositoryProvider.overrideWith(
    (ref) => apiPosts
        ? ShopRepositoryApi(dio: ref.watch(apiClientProvider))
        : ShopRepositoryFake(),
  ),
  earningsRepositoryProvider.overrideWith(
    (ref) =>
        earningsRepository ??
        (apiEarnings
            ? EarningsRepositoryApi(dio: ref.watch(apiClientProvider))
            // The designer state follows the TEST_MODE persona, so
            // `SAMPLE_VIEWER=designer` opens the designer-only screens.
            : EarningsRepositoryFake(
                viewer: ref.watch(viewerPersonaProvider).username,
              )),
  ),
  // The social set (D84: specified, not built on the API yet): TEST_MODE
  // fakes over the shared sample world, each behind its repository
  // interface so the real API slots in later. [viewerPersona] switches the
  // phone to the designer (`--dart-define=SAMPLE_VIEWER=designer`), so
  // designer-only screens open on a device.
  viewerPersonaProvider.overrideWith(
    (ref) =>
        viewerPersona ??
        ViewerPersona.parse(const String.fromEnvironment('SAMPLE_VIEWER')),
  ),
  // Off the API the signed-in account is [signedInViewer], else the persona
  // the social fakes are seeded for, an adult; a designer turned on in the
  // earnings fake opens designer screens too.
  if (!apiAuth)
    signedInViewerProvider.overrideWith((ref) async {
      if (signedInViewer != null) return signedInViewer;
      final persona = ref.watch(viewerPersonaProvider);
      final status = await ref.watch(earningsRepositoryProvider).status();
      // A photo the person set on Edit Profile (or removed) shows on every
      // screen that shows the account: the fake account keeps it.
      final profiles = ref.watch(profileRepositoryProvider);
      final account =
          profiles is ProfileRepositoryFake && profiles.avatarChanged
          ? await profiles.me()
          : null;
      final own = account != null && account.username == persona.username;
      return SignedInViewer(
        id: persona.username,
        username: persona.username,
        displayName: persona.person.displayName,
        avatarUrl: own ? account.avatarUrl : persona.person.avatarAsset,
        isDesigner: persona.isDesigner || status.enabled,
        isStaff: persona.isStaff,
        isAdult: true,
      );
    }),
  storyRepositoryProvider.overrideWith(
    (ref) =>
        storyRepository ??
        (apiSocial && _storyStates.isEmpty
            ? StoryRepositoryApi(
                dio: _socialDio(ref),
                viewer: ref.watch(apiViewerProvider),
              )
            : StoryRepositoryFake(
                viewer: ref.watch(viewerPersonaProvider).username,
                // The define is invisible to the analyzer.
                // ignore: avoid_redundant_argument_values
                states: _storyStates == 'file' ? '' : _storyStates,
              )),
  ),
  reelRepositoryProvider.overrideWith(
    (ref) =>
        reelRepository ??
        (apiSocial && !_reelStates && _storyStates != 'file'
            ? ReelRepositoryApi(dio: _socialDio(ref))
            : ReelRepositoryFake(
                viewer: ref.watch(viewerPersonaProvider).username,
                // ignore: avoid_redundant_argument_values, an unset define hides nothing.
                postStateOf: _storyStates == 'file' ? storyProofState : null,
              )),
  ),
  adsRepositoryProvider.overrideWith(
    (ref) =>
        adsRepository ??
        (apiSocial
            ? AdsRepositoryApi(dio: _socialDio(ref), store: store)
            : AdsRepositoryFake(
                viewer: ref.watch(viewerPersonaProvider).username,
                apple: isIosApp,
              )),
  ),
  uploadGateWarmerProvider.overrideWith(
    (ref) => apiSocial || apiPosts || apiMeasurements
        ? UploadGateWarmer(ref.watch(apiClientProvider))
        : UploadGateWarmer.none(),
  ),
  iapStoreProvider.overrideWith(
    (ref) => iapStore ?? (apiSocial ? IapStoreStoreKit() : IapStoreFake()),
  ),
  feedRepositoryProvider.overrideWith(
    (ref) =>
        feedRepository ??
        (apiSocial
            ? FeedRepositoryApi(dio: _socialDio(ref))
            : FeedRepositoryFake(
                posts: ref.watch(postRepositoryProvider),
                reels: ref.watch(reelRepositoryProvider),
                ads: ref.watch(adsRepositoryProvider),
              )),
  ),
  realtimeClientProvider.overrideWith(
    (ref) =>
        realtimeClient ??
        (apiSocial
            ? RealtimeClientSocket(ticket: dioTicket(_socialDio(ref)))
            : RealtimeClientIdle()),
  ),
  conversationRepositoryProvider.overrideWith(
    (ref) =>
        conversationRepository ??
        (apiSocial
            ? ConversationRepositoryApi(
                dio: _socialDio(ref),
                viewer: ref.watch(apiViewerProvider),
              )
            : ConversationRepositoryFake(
                viewer: ref.watch(viewerPersonaProvider).username,
                // The define is invisible to the analyzer.
                // ignore: avoid_redundant_argument_values
                states: _messageStates,
              )),
  ),
  liveRepositoryProvider.overrideWith(
    (ref) =>
        liveRepository ??
        (apiSocial && !_discoverStates
            ? LiveRepositoryApi(dio: _socialDio(ref))
            : LiveRepositoryFake(
                viewer: ref.watch(viewerPersonaProvider).username,
                // The define is invisible to the analyzer.
                // ignore: avoid_redundant_argument_values
                states: _discoverStates,
              )),
  ),
  liveScaleRepositoryProvider.overrideWith(
    (ref) =>
        liveScaleRepository ??
        (apiSocial && !_discoverStates
            ? LiveScaleRepositoryApi(dio: _socialDio(ref))
            : LiveScaleRepositoryFake(looks: sampleRunwayLooks)),
  ),
  eventRepositoryProvider.overrideWith(
    (ref) =>
        eventRepository ??
        (apiSocial
            ? EventRepositoryApi(dio: _socialDio(ref))
            : EventRepositoryFake(
                viewer: ref.watch(viewerPersonaProvider).username,
              )),
  ),
  safetyRepositoryProvider.overrideWith(
    (ref) =>
        safetyRepository ??
        (apiSocial
            ? SafetyRepositoryApi(dio: _socialDio(ref))
            : SafetyRepositoryFake()),
  ),
  tryOnRepositoryProvider.overrideWith(
    (ref) =>
        tryOnRepository ??
        (apiSocial
            ? TryOnRepositoryApi(_socialDio(ref))
            : TryOnRepositoryFake()),
  ),
  portraitRepositoryProvider.overrideWith(
    (ref) =>
        portraitRepository ??
        (apiSocial
            ? PortraitRepositoryApi(_socialDio(ref))
            : PortraitRepositoryFake(
                bodyChoice: () async =>
                    (await ref.read(profileRepositoryProvider).me())
                        ?.bodyChoice,
              )),
  ),
  sketchRepositoryProvider.overrideWith(
    (ref) =>
        sketchRepository ??
        (apiSocial
            ? SketchRepositoryApi(_socialDio(ref))
            : SketchRepositoryFake()),
  ),
  referenceRepositoryProvider.overrideWith(
    (ref) =>
        referenceRepository ??
        (apiAuth
            ? ReferenceRepositoryApi(_socialDio(ref))
            : const ReferenceRepositoryFake()),
  ),
];

/// The real auth override (§9): the API's Google SSO handoff in a
/// browser tab, the session token at rest via the persistence seam and
/// sent as a Bearer by the shared [apiClientProvider]. The emailed-code
/// request carries the device check ([platformAppIntegrity]: Play
/// Integrity on Android, App Attest on iPhone); the fake set sends none,
/// like web's TEST_MODE. [fakeRepositoryOverrides] builds the same
/// repository when `apiAuth` is set.
Override apiAuthRepositoryOverride() =>
    authRepositoryProvider.overrideWith((ref) {
      final dio = ref.watch(apiClientProvider);
      return AuthRepositoryApi(
        dio: dio,
        persistenceService: ref.watch(persistenceServiceProvider),
        integrity: platformAppIntegrity(dio),
        nativeApple: platformNativeAppleSignIn(),
        beforeSignOut: () => ref.read(pushRegistrarProvider).forget(),
      );
    });
