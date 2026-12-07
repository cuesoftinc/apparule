import 'package:apparule/src/app/bootstrap.dart';
import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:apparule/src/features/feed/data/media_picker_service_live.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service_haishin.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service_files.dart';
import 'package:apparule/src/features/measurements/data/camera_service_live.dart';
import 'package:apparule/src/features/stories/data/story_proof.dart';

/// prod entrypoint (the default): bare applicationId
/// `io.cuesoft.apparule`, env from your secrets manager
/// (`--dart-define-from-file=env/prod.json`, see env/README.md).
///
/// Auth, posts, measurements, orders and social ride the API when `API_URL`
/// is set; that file also carries
/// `APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER`, which the emailed-code
/// device check on Android reads.
Future<void> main() => bootstrap(
  flavor: AppFlavor.prod,
  // The real C6 viewfinder and the real C15 photo picker (hardware and
  // the photo library aren't env-gated the way `*Remote` repositories
  // are); measurements and posts go to the API when API_URL is set.
  overrides: fakeRepositoryOverrides(
    // ignore: avoid_redundant_argument_values, unset API_URL leaves the fake.
    apiAuth: const String.fromEnvironment('API_URL') != '',
    // SOCIAL_FAKE=true keeps the sample posts and social world on a dev phone.
    apiPosts:
        // ignore: avoid_redundant_argument_values, unset API_URL leaves the fake.
        const String.fromEnvironment('API_URL') != '' &&
        const String.fromEnvironment('SOCIAL_FAKE') != 'true',
    // ignore: avoid_redundant_argument_values, unset API_URL leaves the fake.
    apiMeasurements: const String.fromEnvironment('API_URL') != '',
    // Orders and designer earnings ride the engine's /requests and
    // /designer routes whenever the API is set.
    // ignore: avoid_redundant_argument_values, unset API_URL leaves the fake.
    apiOrders: const String.fromEnvironment('API_URL') != '',
    // ignore: avoid_redundant_argument_values, unset API_URL leaves the fake.
    apiEarnings: const String.fromEnvironment('API_URL') != '',
    apiSocial:
        // ignore: avoid_redundant_argument_values, unset API_URL leaves the fake.
        const String.fromEnvironment('API_URL') != '' &&
        const String.fromEnvironment('SOCIAL_FAKE') != 'true',
    // CAPTURE_PHOTOS=files reads each pose's frame from the app's storage
    // (dev proof on a phone), with no camera access asked.
    // CAPTURE_PHOTOS=sample serves the bundled sample frame, so a phone
    // picture shows no room or person.
    cameraService: switch (const String.fromEnvironment('CAPTURE_PHOTOS')) {
      'files' => CameraServiceFiles(),
      'sample' => CameraServiceFake(),
      'proof' => CameraServiceProof(),
      _ => CameraServiceLive(),
    },
    broadcastService: BroadcastServiceHaishin(),
    mediaPickerService: MediaPickerServiceLive(),
  ),
);
