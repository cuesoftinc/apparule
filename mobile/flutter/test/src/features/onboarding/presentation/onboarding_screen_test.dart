import 'package:apparule/src/app/boot_screen.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/brand_mark.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:apparule/src/core/ui/page_dots.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:apparule/src/features/onboarding/presentation/onboarding_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/in_memory_persistence.dart';
import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/pump_component.dart'
    show colorsOf, fillOf, focusRingOf;
import '../../../../helpers/reduced_motion.dart';

/// The five pages exactly as the landing words them (C36).
const List<({String eyebrow, String title, String body, String? badge})>
_pages = <({String eyebrow, String title, String body, String? badge})>[
  (
    eyebrow: 'The Fashion Social App',
    title: 'Where Fashion Walks',
    body:
        'Follow designers, like their looks and watch their runway walks, '
        'then try any look on your own 3D body before you order.',
    badge: 'Runway Walk',
  ),
  (
    eyebrow: 'Shop the Feed',
    title: 'Looks from Designers You Follow',
    body:
        'Scroll looks from designers, see how each one fits you and '
        'order it made to measure.',
    badge: 'Fits You',
  ),
  (
    eyebrow: 'How It Works',
    title: 'From Two Photos to Made to Measure',
    body:
        'No tape measure and no guessing a size. Your phone reads your '
        'measurements and each designer cuts to your numbers.',
    badge: '3D Preview',
  ),
  (
    eyebrow: 'Try Looks On',
    title: 'Sketch to 3D Garment',
    body:
        'A flat designer sketch lifts off the page and becomes a draped 3D '
        'garment in the colour and fabric you pick.',
    badge: 'Made to Measure',
  ),
  (
    eyebrow: 'For Designers',
    title: 'Sell Made to Measure without the Back and Forth',
    body:
        'Upload your designs, sketch new ones and take orders cut to each '
        'customer’s measurements.',
    badge: null,
  ),
];

const Size _iosPhone = Size(393, 852);
const Size _androidPhone = Size(412, 915);

void _useView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// A relaunch over what the previous run persisted: SharedPreferences is
/// re-seeded from the stored values, the session slot is reused.
Future<Map<String, Object>> _storedPreferences() async {
  final prefs = await SharedPreferences.getInstance();
  return <String, Object>{
    for (final key in prefs.getKeys()) key: prefs.get(key)!,
  };
}

Future<void> _expectPage(WidgetTester tester, int index) async {
  final page = _pages[index];
  expect(find.text(page.eyebrow), findsOneWidget, reason: 'eyebrow $index');
  expect(find.text(page.title), findsOneWidget, reason: 'title $index');
  expect(find.text(page.body), findsOneWidget, reason: 'body $index');
  if (page.badge != null) {
    expect(find.text(page.badge!), findsOneWidget, reason: 'badge $index');
  }
}

void main() {
  group('first launch', () {
    testWidgets('a signed-out first launch shows the onboarding, not C1, '
        'after the boot frame', (tester) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        preferences: <String, Object>{'onboarding_seen': false},
        settle: false,
      );
      expect(find.byType(BootScreen), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);

      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
      expect(find.byType(BootScreen), findsNothing);
      await _expectPage(tester, 0);
    });

    testWidgets('the second launch skips it and lands on C1', (tester) async {
      final persistence = InMemoryPersistenceService();
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        persistenceService: persistence,
        preferences: <String, Object>{'onboarding_seen': false},
      );
      expect(find.byType(OnboardingScreen), findsOneWidget);

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget);

      // "Relaunch": a fresh app over what the first run persisted.
      final stored = await _storedPreferences();
      expect(stored['onboarding_seen'], isTrue);
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        persistenceService: persistence,
        preferences: stored,
      );

      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('a restored session goes straight home and never meets the '
        'onboarding', (tester) async {
      final persistence = InMemoryPersistenceService()
        ..sessionToken = AuthRepositoryFake.fakeSessionToken;
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        persistenceService: persistence,
        preferences: <String, Object>{
          'onboarding_seen': false,
        },
      );

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);
    });

    testWidgets('Get Started on the last page goes to C1 and sets the flag', (
      tester,
    ) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        preferences: <String, Object>{'onboarding_seen': false},
      );
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Get Started'), findsOneWidget);

      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();

      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect((await _storedPreferences())['onboarding_seen'], isTrue);
    });

    testWidgets('Skip from the middle of the pages goes to C1 and sets the '
        'flag', (tester) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        preferences: <String, Object>{'onboarding_seen': false},
      );
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await _expectPage(tester, 2);

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(find.byType(SignInScreen), findsOneWidget);
      expect((await _storedPreferences())['onboarding_seen'], isTrue);
    });

  });

  group('OnboardingScreen', () {
    Future<void> pump(
      WidgetTester tester, {
      Size size = _iosPhone,
      ThemeMode mode = ThemeMode.light,
      AppPlatform platform = AppPlatform.ios,
    }) async {
      _useView(tester, size);
      await tester.pumpApp(
        reducedMotion: true,
        OnboardingScreen(platform: platform),
        themeMode: mode,
      );
      await tester.pumpAndSettle();
    }

    Future<void> next(WidgetTester tester) async {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }

    testWidgets('each page carries its own copy, in order', (tester) async {
      await pump(tester);
      for (var i = 0; i < _pages.length; i++) {
        await _expectPage(tester, i);
        // Only the current page's copy is on screen.
        for (var j = 0; j < _pages.length; j++) {
          if (j != i) {
            expect(find.text(_pages[j].title), findsNothing);
          }
        }
        if (i < _pages.length - 1) await next(tester);
      }
    });

    testWidgets('Skip shows on pages 1 to 4 and is hidden on page 5', (
      tester,
    ) async {
      await pump(tester);
      for (var i = 0; i < 4; i++) {
        expect(find.text('Skip'), findsOneWidget, reason: 'page ${i + 1}');
        await next(tester);
      }
      expect(find.text('Skip'), findsNothing);
      expect(find.text('Next'), findsNothing);
      expect(find.text('Get Started'), findsOneWidget);
    });

    testWidgets('swiping moves between pages both ways', (tester) async {
      await pump(tester);
      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      await tester.pumpAndSettle();
      await _expectPage(tester, 1);
      expect(
        tester.widget<AppPageDots>(find.byType(AppPageDots)).page,
        2,
        reason: 'dots follow the swipe',
      );

      await tester.drag(find.byType(PageView), const Offset(300, 0));
      await tester.pumpAndSettle();
      await _expectPage(tester, 0);
      expect(tester.widget<AppPageDots>(find.byType(AppPageDots)).page, 1);
    });

    testWidgets('the page dots are one control named for the page', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      expect(find.bySemanticsLabel('1 / 5'), findsOneWidget);
      await next(tester);
      expect(find.bySemanticsLabel('2 / 5'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('reduced motion moves a page with no animation', (
      tester,
    ) async {
      disableTestAnimations(tester);
      await pump(tester);
      await tester.tap(find.text('Next'));
      await tester.pump();
      await tester.pump();
      await _expectPage(tester, 1);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('clickable controls show the pointer cursor', (tester) async {
      await pump(tester);
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      for (final label in <String>['Skip', 'Next']) {
        await gesture.moveTo(tester.getCenter(find.text(label)));
        await tester.pump();
        expect(
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
          SystemMouseCursors.click,
          reason: label,
        );
      }
    });

    testWidgets('Next shows a pressed state and a focus ring', (tester) async {
      await pump(tester);
      final colors = colorsOf(Brightness.light);
      final press = await tester.startGesture(
        tester.getCenter(find.text('Next')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.descendant(
          of: find.widgetWithText(Button, 'Next'),
          matching: fillOf(colors.overlayPressed),
        ),
        findsOneWidget,
      );
      await press.cancel();
      await tester.pump(const Duration(milliseconds: 300));

      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 300));
      expect(focusRingOf(colors.focusRing), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
    }

    testWidgets(
      'iOS: 48 px md-radius button, full-width picture, 224 px copy',
      (tester) async {
        await pump(tester);
        final next = find.widgetWithText(Button, 'Next');
        final size = tester.getSize(next);
        expect(size.height, 48);
        expect(size.width, _iosPhone.width - 40);
        expect(
          _buttonDecoration(tester).borderRadius,
          BorderRadius.circular(12),
        );
        // 34 px under the button, 12 above, 16 of dots with 8 above them.
        expect(tester.getRect(next).bottom, _iosPhone.height - 34);
        final pageView = tester.getRect(find.byType(PageView));
        expect(pageView.top, 48);
        expect(
          pageView.bottom,
          tester.getRect(find.byType(AppPageDots)).top - 8,
        );
        _expectCopyBelowPicture(tester);
        final skip = tester.getRect(find.widgetWithText(Button, 'Skip'));
        expect(skip.height, 48);
        expect(skip.right, _iosPhone.width - 12);
      },
    );

    testWidgets('Android: 48 px pill button, full-width picture, 224 px copy', (
      tester,
    ) async {
      await pump(tester, size: _androidPhone, platform: AppPlatform.android);
      final next = find.widgetWithText(Button, 'Next');
      expect(tester.getSize(next).height, 48);
      expect(
        _buttonDecoration(tester).borderRadius,
        BorderRadius.circular(100),
      );
      expect(tester.getRect(next).bottom, _androidPhone.height - 34);
      _expectCopyBelowPicture(tester);
      final skip = tester.getRect(find.widgetWithText(Button, 'Skip'));
      expect(skip.height, 48);
      expect(skip.right, _androidPhone.width - 12);
    });

    for (final platform in <AppPlatform>[
      AppPlatform.ios,
      AppPlatform.android,
    ]) {
      for (final size in <Size>[
        const Size(360, 800),
        const Size(360, 640),
        const Size(320, 568),
        _iosPhone,
        _androidPhone,
      ]) {
      }
    }

  });
}

/// The copy starts 24 px under the picture and fills at least the 224 px
/// Figma block down to the page dots.
void _expectCopyBelowPicture(WidgetTester tester) {
  final picture = tester.getRect(find.byType(Image));
  final eyebrow = tester.getTopLeft(find.text(_pages[0].eyebrow)).dy;
  expect(eyebrow, picture.bottom + 24);
  expect(
    tester.getRect(find.byType(PageView)).bottom - picture.bottom,
    greaterThanOrEqualTo(224),
  );
}

BoxDecoration _buttonDecoration(WidgetTester tester) {
  final container = tester.widget<Container>(
    find
        .descendant(
          of: find.widgetWithText(Button, 'Next'),
          matching: find.byWidgetPredicate(
            (w) => w is Container && w.decoration is BoxDecoration,
          ),
        )
        .first,
  );
  return container.decoration! as BoxDecoration;
}

Color? _buttonFill(WidgetTester tester) => _buttonDecoration(tester).color;

Color? _labelColor(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;
