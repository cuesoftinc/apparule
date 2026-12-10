import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_frame.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart' show AppTapArea;
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// Android tablet and unfolded-foldable windows in landscape: the docked rail
/// and the content beside it hold up under side cutouts and system bars.
const List<({String name, Size size})> _androidLarge =
    <({String name, Size size})>[
      (name: '1280x800', size: Size(1280, 800)),
      (name: '900x1200', size: Size(900, 1200)),
      (name: '1200x900', size: Size(1200, 900)),
      (name: '840x480', size: Size(840, 480)),
    ];

/// Side cutout and system bars at 1x: [left] cutout, status bar on top,
/// navigation bar at the bottom.
void _useInsets(
  WidgetTester tester, {
  double left = 0,
  double right = 0,
  double top = 24,
  double bottom = 48,
}) {
  final padding = FakeViewPadding(
    left: left,
    right: right,
    top: top,
    bottom: bottom,
  );
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  addTearDown(() {
    tester.view.resetPadding();
    tester.view.resetViewPadding();
  });
}

const Key _content = Key('content');

void _ignore(AdaptiveDestination _) {}

Future<Rect> _frame(
  WidgetTester tester,
  Size size,
  String path, {
  required double left,
  required double right,
}) async {
  useWindow(tester, size);
  _useInsets(tester, left: left, right: right);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.light(),
      home: Builder(
        builder: (context) => AdaptiveFrame(
          spec: adaptiveSpecFor(path, WindowClass.of(size)),
          platform: AppPlatform.android,
          rail: const Align(
            alignment: Alignment.centerLeft,
            child: Material(
              type: MaterialType.transparency,
              child: AppSideRail(
                active: AdaptiveDestination.home,
                onSelect: _ignore,
                platform: AppPlatform.android,
              ),
            ),
          ),
          child: const SizedBox.expand(key: _content),
        ),
      ),
    ),
  );
  return tester.getRect(find.byKey(_content));
}

void main() {
  for (final size in _androidLarge) {
    for (final cutout in <({String name, double left, double right})>[
      (name: 'no cutout', left: 0, right: 0),
      (name: 'left cutout', left: 48, right: 0),
      (name: 'right cutout', left: 0, right: 48),
    ]) {
      group('${size.name} ${cutout.name}', () {
        testWidgets('the rail fits and stays on screen', (tester) async {
          await _frame(
            tester,
            size.size,
            '/',
            left: cutout.left,
            right: cutout.right,
          );
          expect(tester.takeException(), isNull);
          final rail = tester.getRect(find.byType(AppSideRail));
          expect(rail.left, 0);
          expect(rail.width, 96 + cutout.left);
          final items = find.descendant(
            of: find.byType(AppSideRail),
            matching: find.byType(AppTapArea),
          );
          expect(items, findsNWidgets(AdaptiveDestination.values.length));
          expect(tester.getRect(items.first).left, cutout.left);
        });

        testWidgets('content starts right of the rail, inside the window', (
          tester,
        ) async {
          for (final path in <String>['/', '/discover', '/messages']) {
            final rect = await _frame(
              tester,
              size.size,
              path,
              left: cutout.left,
              right: cutout.right,
            );
            expect(tester.takeException(), isNull);
            expect(
              rect.left,
              greaterThanOrEqualTo(96 + cutout.left),
              reason: path,
            );
            expect(
              rect.right,
              lessThanOrEqualTo(size.size.width),
              reason: path,
            );
          }
        });

        testWidgets('a frame with no rail meets the cutouts it reaches', (
          tester,
        ) async {
          // A held account's page (no rail) spans the window, so it keeps
          // both side cutouts and the bars (C84: no centred column).
          await _frame(
            tester,
            size.size,
            '/parent-approval',
            left: cutout.left,
            right: cutout.right,
          );
          final padding = MediaQuery.paddingOf(
            tester.element(find.byKey(_content)),
          );
          expect(padding.left, cutout.left);
          expect(padding.right, cutout.right);
          expect(padding.top, 24);
          expect(padding.bottom, 48);
        });
      });
    }
  }

  testWidgets('a region frame keeps a right cutout it touches', (tester) async {
    await _frame(
      tester,
      const Size(1280, 800),
      '/messages',
      left: 0,
      right: 48,
    );
    final padding = MediaQuery.paddingOf(tester.element(find.byKey(_content)));
    expect(padding.right, 48);
  });

  testWidgets('every rail item stays reachable in a short window', (
    tester,
  ) async {
    await _frame(tester, const Size(840, 480), '/', left: 48, right: 0);
    final scroll = find.descendant(
      of: find.byType(AppSideRail),
      matching: find.byType(Scrollable),
    );
    expect(scroll, findsOneWidget);
    await tester.drag(scroll, const Offset(0, -400));
    await tester.pump();
    expect(tester.takeException(), isNull);
    final last = find
        .descendant(
          of: find.byType(AppSideRail),
          matching: find.byType(AppTapArea),
        )
        .last;
    expect(tester.getRect(last).bottom, lessThanOrEqualTo(480 - 48 + 0.5));
  });

  group('the booted app on Android', () {
    const families = <String, String>{
      'home': '/',
      'reels': '/reels',
      'messages': '/messages',
      'discover': '/discover',
      'profile': '/profile',
      'post detail': '/post/post-iyabo-agbada-royal',
    };
    for (final size in _androidLarge.take(3)) {
      for (final family in families.entries) {
        testWidgets(
          '${size.name} ${family.key}',
          (tester) async {
            useWindow(tester, size.size);
            _useInsets(tester, left: 48);
            await pumpBootedApp(
              tester,
              reducedMotion: true,
              authRepository: AuthRepositoryFake(
                initialSession: AuthRepositoryFake.seedSession,
              ),
              preferences: <String, Object>{'capture_guide_seen': true},
            );
            routerOf(tester).go(family.value);
            if (family.value == '/reels') {
              for (var i = 0; i < 4; i++) {
                await tester.pump(const Duration(milliseconds: 500));
              }
            } else {
              await tester.pumpAndSettle();
            }
            expect(tester.takeException(), isNull);
            expect(find.byType(AppSideRail), findsOneWidget);
            expect(find.byType(AppTabBar), findsNothing);
            final rail = tester.getRect(find.byType(AppSideRail));
            expect(rail.width, 96 + 48);
          },
          variant: TargetPlatformVariant.only(TargetPlatform.android),
        );
      }
    }
  });
}
