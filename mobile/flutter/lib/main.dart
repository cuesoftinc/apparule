import 'package:apparule/src/app/bootstrap.dart';
import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:apparule/src/features/feed/data/media_picker_service_live.dart';
import 'package:apparule/src/features/measurements/data/camera_service_live.dart';

/// prod entrypoint (the default): bare applicationId
/// `io.cuesoft.apparule`, env from your secrets manager
/// (`--dart-define-from-file=env/prod.json`, see env/README.md).
///
/// Auth is the real API repository ([prodOverrides]), so its `API_URL` and
/// `APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER` must be in that file.
/// Everything else still rides the fake set until the API wave
/// (mobile-implementation.md §1 phase 4).
Future<void> main() => bootstrap(
  flavor: AppFlavor.prod,
  // The real C6 viewfinder and the real C15 photo picker (hardware and
  // the photo library aren't env-gated the way `*Remote` repositories
  // are); measurements and posts still ride the fake set until the API
  // wave.
  overrides: prodOverrides(
    cameraService: CameraServiceLive(),
    mediaPickerService: MediaPickerServiceLive(),
  ),
);
