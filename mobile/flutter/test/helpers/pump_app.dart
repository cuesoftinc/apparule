import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/app/provider_retry.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/media/latest_photo_service.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/body/data/portrait_repository.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/realtime/data/realtime_client.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reviews/data/review_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/sketch/data/sketch_repository.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import 'in_memory_persistence.dart';
import 'reduced_motion.dart';

/// Pumps [widget] inside the chrome every screen expects: a ProviderScope
/// over the `*Fake` repositories (mobile-implementation.md §6), the token
/// themes, and the l10n delegates.
///
/// [authRepository] swaps the auth fake (seeded / recording / throwing)
/// and [cameraService] the camera fake (permission-denied / recording)
/// without duplicating their provider overrides;
/// [postRepository]/[orderRepository]/[notificationRepository] likewise
/// swap the feed/orders wave's fakes (pinned clock, empty bundle,
/// role-switched viewer). `reducedMotion` runs under the platform's
/// reduced-motion flag so skeleton sweeps of pictures that never decode in
/// a widget test stand still and `pumpAndSettle` settles.
extension PumpApp on WidgetTester {
  Future<void> pumpApp(
    Widget widget, {
    bool materialAncestor = true,
    List<Override> overrides = const <Override>[],
    AuthRepository? authRepository,
    AgeConsentRepository? ageConsentRepository,
    CameraService? cameraService,
    MediaPickerService? mediaPickerService,
    LatestPhotoService? latestPhotoService,
    MeasurementRepository? measurementRepository,
    PostRepository? postRepository,
    OrderRepository? orderRepository,
    ReviewRepository? reviewRepository,
    NotificationRepository? notificationRepository,
    ProfileRepository? profileRepository,
    RolesRepository? rolesRepository,
    EarningsRepository? earningsRepository,
    ConversationRepository? conversationRepository,
    RealtimeClient? realtimeClient,
    ReelRepository? reelRepository,
    StoryRepository? storyRepository,
    SafetyRepository? safetyRepository,
    AdsRepository? adsRepository,
    LiveRepository? liveRepository,
    EventRepository? eventRepository,
    TryOnRepository? tryOnRepository,
    PortraitRepository? portraitRepository,
    SketchRepository? sketchRepository,
    ModelsRepository? modelsRepository,
    PressRepository? pressRepository,
    WholesaleRepository? wholesaleRepository,
    ClientBookRepository? clientBookRepository,
    BroadcastService? broadcastService,
    ViewerPersona? viewerPersona,
    SignedInViewer? signedInViewer,
    PersistenceService? persistenceService,
    ThemeMode themeMode = ThemeMode.light,
    bool reducedMotion = false,
    Locale? locale,
  }) {
    if (reducedMotion) disableTestAnimations(this);
    return pumpWidget(
      ProviderScope(
        retry: appProviderRetry,
        overrides: <Override>[
          ...fakeRepositoryOverrides(
            authRepository: authRepository,
            ageConsentRepository: ageConsentRepository,
            // The secure-storage seam has no plugin in widget tests — the
            // in-memory stand-in keeps the fake auth lifecycle hermetic.
            persistenceService:
                persistenceService ?? InMemoryPersistenceService(),
            cameraService: cameraService,
            mediaPickerService: mediaPickerService,
            latestPhotoService: latestPhotoService,
            measurementRepository: measurementRepository,
            postRepository: postRepository,
            orderRepository: orderRepository,
            reviewRepository: reviewRepository,
            notificationRepository: notificationRepository,
            profileRepository: profileRepository,
            rolesRepository: rolesRepository,
            earningsRepository: earningsRepository,
            conversationRepository: conversationRepository,
            realtimeClient: realtimeClient,
            reelRepository: reelRepository,
            storyRepository: storyRepository,
            safetyRepository: safetyRepository,
            adsRepository: adsRepository,
            liveRepository: liveRepository,
            eventRepository: eventRepository,
            tryOnRepository: tryOnRepository,
            portraitRepository: portraitRepository,
            sketchRepository: sketchRepository,
            modelsRepository: modelsRepository,
            pressRepository: pressRepository,
            wholesaleRepository: wholesaleRepository,
            clientBookRepository: clientBookRepository,
            broadcastService: broadcastService,
            viewerPersona: viewerPersona,
            signedInViewer: signedInViewer,
          ),
          ...overrides,
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: themeMode,
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // Bare core/ui modules use ink responses; the transparent
          // Material supplies the required ancestor without changing
          // screen tests (screens bring their own Scaffold).
          home: materialAncestor
              ? Material(type: MaterialType.transparency, child: widget)
              : widget,
        ),
      ),
    );
  }
}
