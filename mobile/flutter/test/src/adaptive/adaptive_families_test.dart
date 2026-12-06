import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// Every screen family opened at each window: nothing throws or overflows at
/// 1x and 2x text, the phone keeps its tab bar and the iPad sizes get the
/// rail with no bottom bar.
const Map<String, String> _families = <String, String>{
  'home': '/',
  'reels': '/reels',
  'messages': '/messages',
  'discover': '/discover',
  'notifications': '/notifications',
  'profile': '/profile',
  'settings': '/settings',
  'settings account': '/settings/account',
  'orders': '/orders',
  'post detail': '/post/post-iyabo-agbada-royal',
  'vault': '/vault',
  'capture': '/capture',
};

void main() {
  for (final size in adaptiveSizes) {
    for (final scale in <double>[1, 2]) {
      group('${size.name} at ${scale}x text', () {
        for (final family in _families.entries) {
          testWidgets(family.key, (tester) async {
            useWindow(tester, size.size, textScale: scale);
            await pumpBootedApp(
              tester,
              reducedMotion: true,
              authRepository: AuthRepositoryFake(
                initialSession: AuthRepositoryFake.seedSession,
              ),
              preferences: <String, Object>{'capture_guide_seen': true},
            );
            routerOf(tester).go(family.value);
            if (family.value == '/reels' || family.value == '/orders') {
              // A playing reel and the open order's pulsing dot never settle.
              for (var i = 0; i < 4; i++) {
                await tester.pump(const Duration(milliseconds: 500));
              }
            } else {
              await tester.pumpAndSettle();
            }
            expect(tester.takeException(), isNull);
            final phone = size.size.width < 600 || size.size.height < 480;
            if (phone) {
              expect(find.byType(AppSideRail), findsNothing);
            } else if (!family.value.startsWith('/capture')) {
              expect(find.byType(AppSideRail), findsOneWidget);
              expect(find.byType(AppTabBar), findsNothing);
            }
            if (family.value == '/') {
              expect(find.byType(AppShell), findsOneWidget);
              expect(
                find.byType(AppTabBar),
                phone ? findsOneWidget : findsNothing,
              );
            }
          });
        }
      });
    }
  }
}
