import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/media/latest_photo_service_live.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/media_picker_service_live.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service_haishin.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service_files.dart';
import 'package:apparule/src/features/measurements/data/camera_service_live.dart';
import 'package:apparule/src/features/push/data/push_config.dart';
import 'package:apparule/src/features/push/data/push_service.dart';
import 'package:apparule/src/features/push/data/push_service_firebase.dart';
import 'package:apparule/src/features/stories/data/camera_service_proof_fake.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

/// The prod entrypoint's provider set for the given defines
/// (`--dart-define-from-file=env/prod.json`).
///
/// Auth, posts, measurements, orders and social ride the API when [apiUrl]
/// is set. [socialFake] (`SOCIAL_FAKE=true`) keeps the sample posts and
/// social world on a dev phone; [capturePhotos] (`CAPTURE_PHOTOS`) swaps the
/// viewfinder for stored, sample or proof frames. A store build sets neither
/// (tool/store/prod_env_policy.dart refuses them). The capability read names
/// the store of [platform] (the device's own by default), so the server can
/// keep purchases the store does not bill out of the app. [pushService] and
/// [persistenceService] let a test run this set over its own stand-ins.
List<Override> prodOverrides({
  required String apiUrl,
  String socialFake = '',
  String capturePhotos = '',
  TargetPlatform? platform,
  PushConfig push = const PushConfig(),
  PushService? pushService,
  PersistenceService? persistenceService,
}) {
  final api = apiUrl.isNotEmpty;
  final social = api && socialFake != 'true';
  final firebase = PushServiceFirebase(push);
  return fakeRepositoryOverrides(
    apiAuth: api,
    store: storeFor(platform ?? defaultTargetPlatform),
    apiPosts: social,
    apiMeasurements: api,
    apiOrders: api,
    apiEarnings: api,
    apiSocial: social,
    cameraService: switch (capturePhotos) {
      'files' => CameraServiceFiles(),
      'sample' => CameraServiceFake(),
      'proof' => CameraServiceProof(),
      _ => CameraServiceLive(),
    },
    broadcastService: BroadcastServiceHaishin(),
    mediaPickerService: MediaPickerServiceLive(),
    latestPhotoService: LatestPhotoServiceLive(),
    // Push needs the flavor's Firebase project values; without them it is off.
    pushService:
        pushService ??
        (api && firebase.isAvailable ? firebase : const PushServiceOff()),
    persistenceService: persistenceService,
  );
}
