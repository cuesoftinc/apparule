import 'package:apparule/firebase_options.dart';
import 'package:apparule/src/app/bootstrap.dart';
import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:apparule/src/features/feed/data/media_picker_service_live.dart';
import 'package:apparule/src/features/measurements/data/camera_service_live.dart';

/// prod entrypoint: bare applicationId `io.cuesoft.apparule`.
///
/// Phase 4 (api.md / mobile-implementation.md §1 & §6): overrides every
/// repository with its real remote API implementation over apiClientProvider,
/// including Google SSO auth, FCM push notifications, the live camera
/// viewfinder, and photo picker.
/// The dev entrypoint (main_dev.dart) stays entirely on fakes.
Future<void> main() => bootstrap(
  flavor: AppFlavor.prod,
  firebaseOptions: DefaultFirebaseOptions.currentPlatform,
  overrides: prodRepositoryOverrides(
    cameraService: CameraServiceLive(),
    mediaPickerService: MediaPickerServiceLive(),
  ),
);
