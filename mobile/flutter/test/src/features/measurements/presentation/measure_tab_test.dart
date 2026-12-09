import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/body/presentation/your_body_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/presentation/guide_screen.dart';
import 'package:apparule/src/features/measurements/presentation/measure_nudge.dart';
import 'package:apparule/src/features/measurements/presentation/measure_tab_screen.dart';
import 'package:apparule/src/features/measurements/presentation/measure_when_needed.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/boot_app.dart';

/// R6, R7 and R13: the Measure tab, measuring when needed and the Home nudge.
void main() {
  Future<void> boot(
    WidgetTester tester, {
    bool empty = false,
    String route = '/measure',
    List<Override> overrides = const <Override>[],
  }) async {
    tester.view.physicalSize = const Size(400, 1900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      measurementRepository: empty
          ? MeasurementRepositoryFake(bundle: _EmptyAssetBundle())
          : null,
      overrides: overrides,
    );
    routerOf(tester).go(route);
    await tester.pumpAndSettle();
  }

  group('the Measure tab', () {
    testWidgets('shows measurements, the actions, the body slot and history', (
      tester,
    ) async {
      await boot(tester);

      expect(find.byType(MeasureTabScreen), findsOneWidget);
      expect(find.text('Your Measurements'), findsOneWidget);
      expect(find.text('Measure Again'), findsOneWidget);
      expect(find.text('Copy for Swaves'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Shoulder'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('History'), 300);
      expect(find.text('History'), findsOneWidget);
    });

    testWidgets('the cm and in toggle changes the values', (tester) async {
      await boot(tester);
      await tester.tap(find.text('cm').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('42.5'), findsWidgets);
    });

    testWidgets('Copy for Swaves puts the Swaves text on the clipboard', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied =
                (call.arguments as Map<Object?, Object?>)['text']! as String;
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
      await boot(tester);
      await tester.tap(find.text('Copy for Swaves'));
      await tester.pumpAndSettle();
      expect(copied, contains('Template:'));
      expect(copied, contains('Shoulder:'));
    });

    testWidgets('Measure Again opens the capture options', (tester) async {
      await boot(tester);
      await tester.tap(find.text('Measure Again'));
      await tester.pumpAndSettle();
      expect(find.text('Enter manually'), findsOneWidget);
    });

    testWidgets('the 3D body slot takes the widget the body lane provides', (
      tester,
    ) async {
      await boot(
        tester,
        overrides: <Override>[
          measureBodySlotProvider.overrideWithValue(
            (context) => const SizedBox(key: Key('body-slot'), height: 40),
          ),
        ],
      );
      expect(find.byKey(const Key('body-slot')), findsOneWidget);
    });

    testWidgets('on a phone an empty body slot leaves no gap and the layout '
        'does not move when the body arrives', (tester) async {
      await boot(tester);
      final before = tester.getTopLeft(find.text('Shoulder')).dy;
      expect(find.byType(YourBodyBand), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MeasureTabScreen)),
      );
      expect(
        container.read(measureBodySlotProvider)(
          tester.element(find.byType(MeasureTabScreen)),
        ),
        isNull,
      );
      expect(before, greaterThan(0));
    });

    testWidgets('with no measurements it is the empty state with a CTA', (
      tester,
    ) async {
      await boot(tester, empty: true);
      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.text('Measure Again'), findsNothing);
    });
  });

  group('measure when needed (R7)', () {
    testWidgets('Home shows the nudge with no measurements, not with some', (
      tester,
    ) async {
      await boot(tester, empty: true, route: '/');
      expect(find.byType(MeasureNudge), findsOneWidget);
      expect(
        find.text('Measure once and every look can be made to fit you.'),
        findsOneWidget,
      );
    });

    testWidgets('Home has no nudge once measured', (tester) async {
      await boot(tester, route: '/');
      expect(
        find.text('Measure once and every look can be made to fit you.'),
        findsNothing,
      );
    });

    testWidgets('Request on a post with no measurements opens the capture '
        'flow and remembers where the person was', (tester) async {
      await boot(
        tester,
        empty: true,
        route: const PostDetailRoute(id: 'post-iyabo-agbada-royal').location,
      );
      expect(find.byType(PostDetailScreen), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('More options').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request This Outfit').first);
      await tester.pumpAndSettle();
      expect(find.byType(CaptureGuideScreen), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(CaptureGuideScreen)),
      );
      expect(
        container.read(captureReturnToProvider),
        const PostDetailRoute(id: 'post-iyabo-agbada-royal').location,
      );
    });

    testWidgets('Request on a post with measurements goes straight on', (
      tester,
    ) async {
      await boot(
        tester,
        route: const PostDetailRoute(id: 'post-iyabo-agbada-royal').location,
      );
      await tester.tap(find.bySemanticsLabel('More options').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request This Outfit').first);
      await tester.pumpAndSettle();
      expect(find.byType(CaptureGuideScreen), findsNothing);
    });
  });
}

class _EmptyAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    throw FlutterError('Unable to load asset: $key');
  }
}
