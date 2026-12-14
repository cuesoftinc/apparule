import 'dart:async';
import 'dart:io';

import 'package:apparule/src/core/ui/photo_viewer.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/boot_app.dart';

/// The status bar over every full-screen media route is light, and the page
/// a route pops back to gets its own style back, so the bar is never white
/// on a white page; coming back from a system prompt sends the style again.
void main() {
  late List<Map<String, Object?>> sent;

  Future<void> boot(WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    const insets = FakeViewPadding(top: 24, bottom: 24);
    tester.view.padding = insets;
    tester.view.viewPadding = insets;
    addTearDown(tester.view.reset);
    sent = <Map<String, Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setSystemUIOverlayStyle') {
          sent.add(Map<String, Object?>.from(call.arguments as Map));
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
    );
  }

  Brightness? statusIcons() =>
      SystemChrome.latestStyle?.statusBarIconBrightness;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  // Body Capture's camera is a card on the themed page, so its icons follow
  // the page, not the media.
  final routes = <String, String Function()>{
    'Story camera': () => const StoryCreatorRoute().location,
    'Reel camera': () => const ReelRecordRoute().location,
    'story viewer': () =>
        const StoryViewerRoute(username: 'sartoria.marchetti').location,
    'Reels': () => const ReelsRoute().location,
  };

  for (final entry in routes.entries) {
    testWidgets('${entry.key}: light icons over the media, the page '
        'below gets dark icons back on pop', (tester) async {
      await boot(tester);
      try {
        await settle(tester);
        expect(statusIcons(), Brightness.dark, reason: 'home, before');
        final router = routerOf(tester);
        if (entry.key == 'Reels') {
          router.go(entry.value());
        } else {
          unawaited(router.push<void>(entry.value()));
        }
        await settle(tester);
        expect(statusIcons(), Brightness.light, reason: entry.key);
        if (entry.key == 'Reels') {
          router.go(const HomeRoute().location);
        } else {
          router.pop();
        }
        await settle(tester);
        expect(statusIcons(), Brightness.dark, reason: 'home, after');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('Body Capture: dark icons on its light page, not the media '
      'style', (tester) async {
    await boot(tester);
    try {
      await settle(tester);
      unawaited(routerOf(tester).push<void>(const CaptureRoute().location));
      await settle(tester);
      expect(statusIcons(), Brightness.dark);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('the picture viewer: light icons, dark again on close', (
    tester,
  ) async {
    await boot(tester);
    try {
      await settle(tester);
      final context = tester.element(find.byType(Navigator).first);
      unawaited(
        showPhotoViewer(
          context,
          photos: <ImageProvider<Object>>[MemoryImage(kTransparentPng)],
        ),
      );
      await settle(tester);
      expect(statusIcons(), Brightness.light);
      Navigator.of(context, rootNavigator: true).pop();
      await settle(tester);
      expect(statusIcons(), Brightness.dark);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('back from a system prompt the style is sent again, even '
      'unchanged, so the bar the prompt left never stays', (tester) async {
    await boot(tester);
    try {
      await settle(tester);
      expect(statusIcons(), Brightness.dark);
      sent.clear();
      // The camera's microphone prompt: inactive, then in front again.
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(sent, isNotEmpty);
      expect(sent.last['statusBarIconBrightness'], 'Brightness.dark');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('one owner: the bar style is set through ThemedSystemBars and '
      'MediaSystemBars only', () {
    // Reels draws its own light region; the reels player work owns it.
    const owners = <String>{
      'core/ui/themed_system_bars.dart',
      'features/reels/presentation/reels_screen.dart',
    };
    final found = <String>[];
    for (final file
        in Directory('lib/src')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      final rel = file.path.substring('lib/src/'.length);
      if (owners.contains(rel)) continue;
      final s = file.readAsStringSync();
      if (s.contains('AnnotatedRegion<SystemUiOverlayStyle>') ||
          s.contains('setSystemUIOverlayStyle') ||
          s.contains('systemOverlayStyle:')) {
        found.add(rel);
      }
    }
    expect(found, isEmpty, reason: 'wrap the route in MediaSystemBars');
  });
}

/// A 1x1 transparent PNG for the picture viewer.
final Uint8List kTransparentPng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);
