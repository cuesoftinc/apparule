import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/live_events/data/live_repository_fake.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/boot_app.dart';
import '../test/src/adaptive/adaptive_helpers.dart';

final String _out = Platform.environment['PIC_DIR'] ?? '/tmp/pics';

Future<void> _loadFonts() async {
  const faces = <String, List<String>>{
    'Space Grotesk': <String>[
      'assets/fonts/SpaceGrotesk-Medium.ttf',
      'assets/fonts/SpaceGrotesk-Bold.ttf',
    ],
    'Plus Jakarta Sans': <String>[
      'assets/fonts/PlusJakartaSans-Regular.ttf',
      'assets/fonts/PlusJakartaSans-SemiBold.ttf',
      'assets/fonts/PlusJakartaSans-Bold.ttf',
    ],
  };
  final lucide = FontLoader('packages/lucide_icons_flutter/Lucide')
    ..addFont(rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf'));
  await lucide.load();
  WidgetsApp.debugAllowBannerOverride = false;
  for (final MapEntry(:key, :value) in faces.entries) {
    final loader = FontLoader(key);
    for (final asset in value) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  final image = await tester.runAsync(
    () => captureImage(tester.element(find.byType(MaterialApp).first)),
  );
  final data = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  Directory(_out).createSync(recursive: true);
  File('$_out/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
}

Future<void> _open(
  WidgetTester tester,
  Size size,
  String path, {
  bool designer = true,
}) async {
  useWindow(tester, size);
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    viewerPersona: designer ? ViewerPersona.designer : ViewerPersona.shopper,
    earningsRepository: EarningsRepositoryFake(
      viewer: designer
          ? ViewerPersona.designer.username
          : ViewerPersona.shopper.username,
      resolveDelay: Duration.zero,
    ),
    liveRepository: LiveRepositoryFake(
      viewer: designer ? 'maisonadaora' : 'temi.adeyemi',
    ),
    eventRepository: EventRepositoryFake(
      viewer: designer ? 'maisonadaora' : 'temi.adeyemi',
    ),
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  routerOf(tester).go(path);
  await tester.pump();
}

const _phone = Size(393, 852);
const _ipad = Size(744, 1133);
const _ipadWide = Size(1133, 744);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);
  final routes = <String, String>{
    '01 Runways': '/runways',
    '02 Fashion Weeks': '/fashion-weeks',
    '03 Fashion Week': '/fashion-weeks/fw-afw-nigeria',
    '04 Events': '/events',
    '05 Event': '/events/evt-bridal-runway',
    '06 Event Create': '/events/new',
    '07 Event Attendees': '/events/evt-bridal-runway/attendees',
    '08 Live Viewer': '/live/live-ifeoma-fittings',
    '09 Go Live Setup': '/live/go',
    '10 Go Live Broadcast': '/live/go/broadcast/live-ifeoma-fittings',
    '11 Go Live Summary': '/live/go/summary/live-ifeoma-fittings',
  };
  for (final e in routes.entries) {
    testWidgets('phone ${e.key}', (tester) async {
      await _open(tester, _phone, e.value);
      await _shot(tester, '${e.key} phone Light');
      debugDefaultTargetPlatformOverride = null;
    });
    testWidgets('ipad ${e.key}', (tester) async {
      await _open(tester, _ipad, e.value);
      await _shot(tester, '${e.key} iPad portrait Light');
      debugDefaultTargetPlatformOverride = null;
    });
  }
  for (final e in <String, String>{
    '04 Events': '/events',
    '05 Event': '/events/evt-bridal-runway',
    '08 Live Viewer': '/live/live-ifeoma-fittings',
  }.entries) {
    testWidgets('ipad landscape ${e.key}', (tester) async {
      await _open(tester, _ipadWide, e.value);
      await _shot(tester, '${e.key} iPad landscape Light');
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
