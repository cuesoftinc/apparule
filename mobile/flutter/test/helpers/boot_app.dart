import 'dart:async' show unawaited;

import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/app/provider_retry.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_screen.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/routing/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart'
    show MaterialPageRoute, Navigator, Scaffold;
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import 'in_memory_persistence.dart';
import 'reduced_motion.dart';

/// Boots the full app (router included) over the fake set, optionally
/// seeded — mirrors the entrypoints' composition. [preferences] mocks
/// SharedPreferences (e.g. `{'capture_guide_seen': true}` for a user past
/// the C6 guide's first completion). Every boot starts past the first-run
/// onboarding (`onboarding_seen: true`) so signed-out suites land on C1;
/// pass `'onboarding_seen': false` to start as a first-ever launch.
/// [persistenceService] swaps the
/// in-memory persistence (seed a session marker for a signed-in cold
/// start, or reuse one instance across pumps to simulate a relaunch).
/// [settle] false stops after the FIRST frame — the boot-flow suite
/// asserts the restore gate before the session value lands.
/// [reducedMotion] runs the app under the platform's reduced-motion flag, so
/// the skeleton sweeps of pictures that never decode in a widget test (the
/// seed assets) stand still and `pumpAndSettle` settles.
Future<void> pumpBootedApp(
  WidgetTester tester, {
  AuthRepository? authRepository,
  PersistenceService? persistenceService,
  bool settle = true,
  bool reducedMotion = false,
  CameraService? cameraService,
  MediaPickerService? mediaPickerService,
  MeasurementRepository? measurementRepository,
  PostRepository? postRepository,
  FeedRepository? feedRepository,
  OrderRepository? orderRepository,
  NotificationRepository? notificationRepository,
  ProfileRepository? profileRepository,
  EarningsRepository? earningsRepository,
  ConversationRepository? conversationRepository,
  ReelRepository? reelRepository,
  StoryRepository? storyRepository,
  SafetyRepository? safetyRepository,
  LiveRepository? liveRepository,
  EventRepository? eventRepository,
  BroadcastService? broadcastService,
  ViewerPersona? viewerPersona,
  SignedInViewer? signedInViewer,
  AdsRepository? adsRepository,
  ReferenceRepository? referenceRepository,
  List<Override> overrides = const <Override>[],
  Map<String, Object> preferences = const <String, Object>{},
}) async {
  if (reducedMotion) disableTestAnimations(tester);
  SharedPreferences.setMockInitialValues(<String, Object>{
    'onboarding_seen': true,
    ...preferences,
  });
  await tester.pumpWidget(
    ProviderScope(
      retry: appProviderRetry,
      overrides: <Override>[
        ...fakeRepositoryOverrides(
          authRepository: authRepository,
          // The secure-storage seam has no plugin in widget tests — the
          // in-memory stand-in keeps the fake auth lifecycle hermetic.
          persistenceService:
              persistenceService ?? InMemoryPersistenceService(),
          cameraService: cameraService,
          mediaPickerService: mediaPickerService,
          measurementRepository: measurementRepository,
          postRepository: postRepository,
          feedRepository: feedRepository,
          orderRepository: orderRepository,
          notificationRepository: notificationRepository,
          profileRepository: profileRepository,
          earningsRepository: earningsRepository,
          conversationRepository: conversationRepository,
          reelRepository: reelRepository,
          storyRepository: storyRepository,
          safetyRepository: safetyRepository,
          liveRepository: liveRepository,
          eventRepository: eventRepository,
          broadcastService: broadcastService,
          viewerPersona: viewerPersona,
          signedInViewer: signedInViewer,
          adsRepository: adsRepository,
          referenceRepository: referenceRepository,
        ),
        ...overrides,
      ],
      child: const ApparuleApp(),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

/// The booted app's router — drives typed-route navigation in tests.
GoRouter routerOf(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(ApparuleApp)),
).read(routerProvider);

/// Opens the full-bleed post feed (`HomeFeedScreen`) over the booted app:
/// no tab shows it now that the Reels tab plays Reels.
Future<void> openFullBleedFeed(WidgetTester tester) async {
  unawaited(
    Navigator.of(
      tester.element(find.byType(Scaffold).first),
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => const HomeFeedScreen())),
  );
  await tester.pumpAndSettle();
}
