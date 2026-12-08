import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/data/push_notification_service_fcm.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// Riverpod 3 trimmed flutter_riverpod's export surface — Override lives in
// the annotation package's re-exports.
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

/// Shared bootstrap (mobile-implementation.md §3): binds the flavor and the
/// entrypoint's override set into one ProviderScope and runs the app.
///
/// [firebaseOptions] is the §2 Firebase seam for push: each entrypoint passes
/// its flavor's `DefaultFirebaseOptions.currentPlatform` (generated via
/// `flutterfire configure` into `firebase_options.dart` for prod and
/// `firebase_options_dev.dart` for dev). Auth does not use it (§9).
Future<void> bootstrap({
  required AppFlavor flavor,
  List<Override> overrides = const <Override>[],
  FirebaseOptions? firebaseOptions,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (firebaseOptions != null) {
    try {
      await Firebase.initializeApp(options: firebaseOptions);
      if (flavor == AppFlavor.prod) {
        FirebaseMessaging.onBackgroundMessage(
          firebaseMessagingBackgroundHandler,
        );
      }
    } on Object {
      // Safe fallback when native Firebase platform channels are unavailable
      // (e.g. headless test runners or emulators without Play Services).
    }
  } else if (flavor == AppFlavor.prod) {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    } on Object {
      // Native Firebase config absent.
    }
  }
  runApp(
    ProviderScope(
      overrides: <Override>[
        appFlavorProvider.overrideWith((ref) => flavor),
        ...overrides,
      ],
      child: const ApparuleApp(),
    ),
  );
}
