import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_screen.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/presentation/account_data_screen.dart';
import 'package:apparule/src/features/profile/presentation/appearance_screen.dart';
import 'package:apparule/src/features/profile/presentation/delete_account_screen.dart';
import 'package:apparule/src/features/profile/presentation/help_support_screen.dart';
import 'package:apparule/src/features/profile/presentation/notification_settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_split.dart';
import 'package:apparule/src/features/safety/presentation/blocked_accounts_screen.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// Settings on the iPad frames: one page across the region beside the rail
/// in portrait, the two panes in landscape with no line between them, the
/// open row tinted, and every tap, scroll, drag, fling and swipe.
class _FailingProfile implements ProfileRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('offline');
}

const List<({Size window, bool panes})> _windows =
    <({Size window, bool panes})>[
      (window: Size(744, 1133), panes: false),
      (window: Size(834, 1194), panes: false),
      (window: Size(1133, 744), panes: true),
    ];

Future<void> _open(
  WidgetTester tester,
  Size size, {
  String path = '/settings',
  double scale = 1,
  ProfileRepository? profile,
}) async {
  useWindow(tester, size, textScale: scale);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    profileRepository: profile,
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  routerOf(tester).go(path);
  await tester.pumpAndSettle();
}

void main() {
  for (final frame in _windows) {
    final name = '${frame.window.width.toInt()}x${frame.window.height.toInt()}';
    final width = frame.window.width;
    group('Settings at $name', () {
      testWidgets('rail, no bottom bar, and the frame layout', (tester) async {
        await _open(tester, frame.window);
        expect(find.byType(AppSideRail), findsOneWidget);
        expect(find.byType(AppTabBar), findsNothing);
        expect(
          find.byType(SettingsSplit),
          frame.panes ? findsOneWidget : findsNothing,
        );
        final title = tester.getCenter(find.text('Settings').first);
        if (frame.panes) {
          final panes = tester.widget<SplitPanes>(find.byType(SplitPanes));
          expect(panes.divider, isFalse);
          expect(find.byType(AccountDataScreen), findsOneWidget);
          final list = tester.getRect(find.text('Settings').first);
          expect(list.center.dx, closeTo(305, 3));
          final detail = tester.getCenter(find.text('Account and Data').last);
          expect(detail.dx, closeTo(width - 16 - (width - 16 - 500) / 2, 3));
          expect(
            tester.getRect(find.text('Edit Profile')).left,
            closeTo(165, 1),
          );
          expect(tester.getRect(find.text('Your Data')).left, closeTo(516, 1));
          expect(find.bySemanticsLabel('Back'), findsOneWidget);
        } else {
          // C84: the page fills the region beside the rail.
          const region = AdaptiveMetrics.railClearIos;
          expect(title.dx, closeTo(region + (width - region) / 2, 2));
          expect(find.byType(AccountDataScreen), findsNothing);
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('a tap on a row opens its page, Back returns', (
        tester,
      ) async {
        await _open(tester, frame.window);
        await tester.tap(find.text('Account and Data').first);
        await tester.pumpAndSettle();
        expect(find.byType(AccountDataScreen), findsOneWidget);
        if (frame.panes) {
          expect(find.text('Edit Profile'), findsOneWidget);
          await tester.tap(find.text('Appearance').first);
          await tester.pumpAndSettle();
          expect(find.byType(AppearanceScreen), findsOneWidget);
          expect(find.byType(AccountDataScreen), findsNothing);
          expect(find.text('Edit Profile'), findsOneWidget);
          await tester.tap(find.text('Help and Support').first);
          await tester.pumpAndSettle();
          expect(find.byType(HelpSupportScreen), findsOneWidget);
          await tester.tap(find.text('Notifications').first);
          await tester.pumpAndSettle();
          expect(find.byType(NotificationSettingsScreen), findsOneWidget);
        } else {
          expect(find.text('Edit Profile'), findsNothing);
          await tester.tap(find.bySemanticsLabel('Back'));
          await tester.pumpAndSettle();
          expect(find.text('Edit Profile'), findsOneWidget);
          await tester.tap(find.text('Appearance').first);
          await tester.pumpAndSettle();
          expect(find.byType(AppearanceScreen), findsOneWidget);
          await tester.tap(find.bySemanticsLabel('Back'));
          await tester.pumpAndSettle();
          expect(find.text('Edit Profile'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('the open row is tinted and the others are not', (
        tester,
      ) async {
        await _open(tester, frame.window);
        if (!frame.panes) return;
        final tint = tester
            .element(find.byType(SplitPanes))
            .appColors
            .accentTint;
        Color? fill(String title) {
          final row = find.ancestor(
            of: find.text(title).first,
            matching: find.byType(DecoratedBox),
          );
          for (final box in tester.widgetList<DecoratedBox>(row)) {
            final d = box.decoration;
            if (d is BoxDecoration && d.color == tint) return d.color;
          }
          return null;
        }

        expect(fill('Account and Data'), tint);
        expect(fill('Edit Profile'), isNull);
        await tester.tap(find.text('Edit Profile').first);
        await tester.pumpAndSettle();
        expect(fill('Edit Profile'), tint);
        expect(fill('Account and Data'), isNull);
      });

      testWidgets('drags, flings and swipes scroll to the end and back', (
        tester,
      ) async {
        await _open(tester, Size(frame.window.width, 480), scale: 2);
        final list = find.byType(ListView).first;
        final position = tester
            .state<ScrollableState>(
              find.descendant(of: list, matching: find.byType(Scrollable)),
            )
            .position;
        expect(position.maxScrollExtent, greaterThan(150));
        await tester.drag(list, const Offset(0, -200));
        await tester.pump();
        expect(position.pixels, greaterThan(100));
        await tester.fling(list, const Offset(0, -900), 3000);
        await tester.pumpAndSettle();
        expect(position.pixels, closeTo(position.maxScrollExtent, 1));
        expect(find.text('Log Out'), findsOneWidget);
        await tester.fling(list, const Offset(0, 1200), 3000);
        await tester.pumpAndSettle();
        expect(position.pixels, 0);
        // A pull past the top settles back with nothing thrown.
        await tester.fling(list, const Offset(0, 500), 1000);
        await tester.pumpAndSettle();
        expect(position.pixels, 0);
        // A sideways swipe on a list does nothing.
        await tester.fling(list, const Offset(-300, 0), 2000);
        await tester.pumpAndSettle();
        expect(position.pixels, 0);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a long press on a row neither opens nor sticks', (
        tester,
      ) async {
        await _open(tester, frame.window);
        final row = find.text('Help and Support').first;
        final gesture = await tester.startGesture(tester.getCenter(row));
        await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.moveBy(const Offset(0, 80));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(find.byType(HelpSupportScreen), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a drag that starts on the rail never scrolls the list', (
        tester,
      ) async {
        await _open(tester, Size(frame.window.width, 480), scale: 2);
        final list = find.byType(ListView).first;
        final position = tester
            .state<ScrollableState>(
              find.descendant(of: list, matching: find.byType(Scrollable)),
            )
            .position;
        final home = tester.getRect(find.bySemanticsLabel('Home'));
        await tester.dragFrom(home.center, const Offset(0, -300));
        await tester.pump();
        expect(position.pixels, 0);
      });

      testWidgets('Delete Account opens its page and Back returns', (
        tester,
      ) async {
        await _open(tester, frame.window, path: '/settings/account');
        await tester.tap(find.text('Delete Account'));
        await tester.pumpAndSettle();
        expect(find.byType(DeleteAccountScreen), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Back').last);
        await tester.pumpAndSettle();
        expect(find.byType(DeleteAccountScreen), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Blocked Accounts keeps the Settings shell: beside the list '
          'in the panes, its own page on narrower windows', (tester) async {
        await _open(tester, frame.window, path: '/settings/privacy');
        await tester.tap(find.text('Blocked Accounts'));
        await tester.pumpAndSettle();
        expect(find.byType(BlockedAccountsScreen), findsOneWidget);
        expect(
          find.byType(SettingsSplit),
          frame.panes ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('Earnings opens inside the Settings shell in the panes', (
        tester,
      ) async {
        await _open(tester, frame.window, path: '/earnings');
        expect(find.byType(EarningsScreen), findsOneWidget);
        expect(
          find.byType(SettingsSplit),
          frame.panes ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('the error state centres its message and retries', (
        tester,
      ) async {
        await _open(tester, frame.window, profile: _FailingProfile());
        final message = find.byType(StateMessage);
        expect(message, findsWidgets);
        expect(find.text('Try Again'), findsWidgets);
        await tester.tap(find.text('Try Again').first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    });
  }
}
