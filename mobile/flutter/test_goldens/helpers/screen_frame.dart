import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import 'adaptive_golden.dart';
import 'in_memory_persistence.dart';

/// Frames a SCREEN for a golden scenario: phone-sized box (or [size], for a
/// part that is not a whole screen), the fake provider set, and the l10n
/// delegates (alchemist's harness supplies the MaterialApp + theme around
/// this). A medium or expanded [size] is framed in the real AdaptiveFrame
/// with the rail [path] gets (adaptive_golden.dart).
Widget screenFrame(
  Widget screen, {
  Size size = const Size(390, 844),
  String path = '/',
  List<Override> overrides = const <Override>[],
  AuthRepository? authRepository,
  CameraService? cameraService,
  MediaPickerService? mediaPickerService,
  MeasurementRepository? measurementRepository,
  PostRepository? postRepository,
  OrderRepository? orderRepository,
  NotificationRepository? notificationRepository,
  ProfileRepository? profileRepository,
  EarningsRepository? earningsRepository,
  SafetyRepository? safetyRepository,
}) {
  return ProviderScope(
    overrides: <Override>[
      ...fakeRepositoryOverrides(
        authRepository: authRepository,
        // The secure-storage seam has no plugin in golden runs — the
        // in-memory stand-in keeps the fake auth lifecycle hermetic.
        persistenceService: InMemoryPersistenceService(),
        cameraService: cameraService,
        mediaPickerService: mediaPickerService,
        measurementRepository: measurementRepository,
        postRepository: postRepository,
        orderRepository: orderRepository,
        notificationRepository: notificationRepository,
        profileRepository: profileRepository,
        earningsRepository: earningsRepository,
        safetyRepository: safetyRepository,
      ),
      ...overrides,
    ],
    child: Localizations(
      locale: const Locale('en'),
      delegates: appLocalizationsDelegates,
      // The frame is the window: a phone frame reads the compact class and
      // its own width whatever surface the harness pumps first.
      child: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(size: size),
          child: WindowInfo(
            size: size,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: adaptiveFrame(screen, size, path: path),
            ),
          ),
        ),
      ),
    ),
  );
}
