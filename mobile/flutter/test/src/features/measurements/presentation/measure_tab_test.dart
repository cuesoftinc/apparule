import 'package:apparule/src/core/ui/accuracy_disclaimer.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/measurement_row.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/core/ui/value_pill.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/body/data/portrait_repository_fake.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/body_3d.dart';
import 'package:apparule/src/features/body/presentation/body_look_picker.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/presentation/guide_screen.dart';
import 'package:apparule/src/features/measurements/presentation/measure_body_panel.dart';
import 'package:apparule/src/features/measurements/presentation/measure_nudge.dart';
import 'package:apparule/src/features/measurements/presentation/measure_rings.dart';
import 'package:apparule/src/features/measurements/presentation/measure_tab_screen.dart';
import 'package:apparule/src/features/measurements/presentation/measure_when_needed.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_photo.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/icon_action.dart';
import '../../../../helpers/load_fonts.dart';

/// R6, R7 and R13: the Measure tab, measuring when needed and the Home nudge.
void main() {
  setUpAll(loadAppFonts);

  Future<void> boot(
    WidgetTester tester, {
    bool empty = false,
    String route = '/measure',
    bool settle = true,
    List<Override> overrides = const <Override>[],
    PortraitRepositoryFake? portrait,
    BodyViewerSurfaceBuilder? surface,
  }) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      settle: settle,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      portraitRepository:
          portrait ?? (PortraitRepositoryFake()..renderUnavailable = true),
      measurementRepository: empty
          ? MeasurementRepositoryFake(bundle: _EmptyAssetBundle())
          : null,
      overrides: <Override>[
        measureBodySurfaceProvider.overrideWithValue(
          surface ??
              (context, spec) =>
                  _DrawnSurface(key: const Key('surface'), spec: spec),
        ),
        ...overrides,
      ],
    );
    routerOf(tester).go(route);
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> dragSheet(WidgetTester tester, double dy) async {
    await tester.drag(find.text('Your Measurements'), Offset(0, dy));
    await tester.pumpAndSettle();
  }

  Finder ring(String name) => find.bySemanticsLabel(RegExp('^$name \\d'));

  group('the Measure tab', () {
    testWidgets('rests at the peek: the key figures and Measure Again', (
      tester,
    ) async {
      await boot(tester);

      expect(find.byType(MeasureTabScreen), findsOneWidget);
      expect(find.text('Your Measurements'), findsOneWidget);
      for (final key in <String>['Bust', 'Waist', 'Hip']) {
        expect(find.byKey(Key('measure-key-$key')), findsOneWidget);
      }
      expect(find.text('38.0 in'), findsOneWidget);
      // The rows and the filters wait for the half stop.
      expect(find.byType(AppMeasurementRow), findsNothing);
      expect(find.text('Needs Check 1'), findsNothing);

      await tester.tap(find.text('Measure Again'));
      await tester.pumpAndSettle();
      expect(find.text('Enter manually'), findsOneWidget);
    });

    testWidgets('the sheet goes peek, half and full, and the full header '
        'stays pinned while only the rows scroll', (tester) async {
      await boot(tester);
      final peekTop = tester.getTopLeft(find.text('Your Measurements')).dy;

      await dragSheet(tester, -230);
      expect(find.text('Needs Check 1'), findsOneWidget);
      expect(find.text('Shoulder'), findsOneWidget);
      final halfTop = tester.getTopLeft(find.text('Your Measurements')).dy;
      expect(halfTop, lessThan(peekTop));

      await dragSheet(tester, -900);
      final fullTop = tester.getTopLeft(find.text('Your Measurements')).dy;
      expect(fullTop, lessThan(halfTop));
      final scroll = find.descendant(
        of: find.byType(DraggableScrollableSheet),
        matching: find.byType(CustomScrollView),
      );
      final unit = tester.getTopLeft(find.text('cm').first);
      await tester.drag(scroll, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Your Measurements')).dy, fullTop);
      expect(tester.getTopLeft(find.text('cm').first), unit);
      expect(
        tester.widget<CustomScrollView>(scroll).controller!.offset,
        greaterThan(0),
      );

      // The first pull returns the rows to the top; the second lowers it.
      await dragSheet(tester, 1400);
      await dragSheet(tester, 1400);
      expect(find.text('Needs Check 1'), findsNothing);
    });

    testWidgets('the rows are grouped head to toe, and the last rests above '
        'the tab bar', (tester) async {
      await boot(tester);
      await dragSheet(tester, -1400);
      expect(find.text('Upper Body'), findsOneWidget);
      final scroll = find.descendant(
        of: find.byType(DraggableScrollableSheet),
        matching: find.byType(CustomScrollView),
      );
      await tester.drag(scroll, const Offset(0, -9000));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(AccuracyDisclaimer)).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(AppTabBar)).top),
      );
    });

    testWidgets('a row opens in place and lights its ring, a second tap '
        'closes it', (tester) async {
      await boot(tester);
      await dragSheet(tester, -230);
      expect(find.byType(AppMeasurementDetail), findsNothing);

      await tester.tap(find.text('Bust'));
      await tester.pumpAndSettle();
      expect(find.byType(AppMeasurementDetail), findsOneWidget);
      expect(
        tester.widget<AppValuePill>(find.byType(AppValuePill)).selected,
        isTrue,
      );
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('How to Measure'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(AppMeasurementDetail),
          matching: find.text('Bust'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppMeasurementDetail), findsNothing);
      expect(find.byType(AppValuePill), findsNothing);
    });

    testWidgets('a needs-check row says so; Edit opens the edit sheet', (
      tester,
    ) async {
      await boot(tester);
      await dragSheet(tester, -1400);
      await tester.tap(find.text('Needs Check 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AppMeasurementRow).first);
      await tester.pumpAndSettle();
      expect(
        find.text('This one is less certain. You may want to confirm it.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Edit '), findsWidgets);
    });

    testWidgets('a ring picks its row and raises the sheet to show it', (
      tester,
    ) async {
      await boot(tester);
      expect(find.byType(AppMeasurementDetail), findsNothing);

      await tester.tap(ring('Waist'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppMeasurementDetail),
          matching: find.text('Waist'),
        ),
        findsOneWidget,
      );
      expect(find.text('Needs Check 1'), findsOneWidget);
    });

    testWidgets('Photo swaps the front, side and back renders; a missing '
        'one is off', (tester) async {
      await boot(
        tester,
        portrait: PortraitRepositoryFake(),
        overrides: <Override>[
          measureRendersProvider.overrideWith(
            (ref) async => const BodyRenders(side: '/side.png'),
          ),
        ],
      );
      String? shown() =>
          tester.widget<TryOnPhotoStage>(find.byType(TryOnPhotoStage)).imageUrl;
      final front = shown();
      expect(front, isNot('/side.png'));

      await tester.tap(find.text('Side'));
      await tester.pumpAndSettle();
      expect(shown(), '/side.png');
      expect(find.byType(MeasureRings), findsNothing);

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(shown(), '/side.png');

      await tester.tap(find.text('Front'));
      await tester.pumpAndSettle();
      expect(shown(), front);
    });

    testWidgets('3D aims the camera from Front, Side and Back, and Reset '
        'frames it again', (tester) async {
      final specs = <BodyViewerSurfaceSpec>[];
      await boot(
        tester,
        portrait: PortraitRepositoryFake(),
        surface: (context, spec) {
          specs.add(spec);
          return const SizedBox.expand(key: Key('surface'));
        },
      );
      await tester.tap(find.text('3D'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Side'));
      await tester.pumpAndSettle();
      expect(specs.last.angle, BodyViewAngle.side);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(specs.last.angle, BodyViewAngle.back);

      await tester.tap(iconAction('Reset View'));
      await tester.pumpAndSettle();
      expect(specs.last.angle, BodyViewAngle.front);
      expect(specs.last.resetCount, 1);
    });

    testWidgets('the cm and in toggle changes the values', (tester) async {
      await boot(tester);
      await dragSheet(tester, -230);
      await tester.tap(find.text('cm').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('42.5'), findsWidgets);
    });

    testWidgets('More has Copy Measurements, Hair and Skin and History', (
      tester,
    ) async {
      await boot(tester);
      await tester.tap(iconAction('More'));
      await tester.pumpAndSettle();
      expect(find.text('Copy Measurements'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);

      // Hair and Skin opens the look sheet with the skin tones.
      await tester.tap(find.byKey(const Key('measure-more-look')));
      await tester.pumpAndSettle();
      expect(find.byType(BodyLookPicker), findsOneWidget);
      expect(find.bySemanticsLabel('Ebony'), findsOneWidget);
    });

    // Owner rule (iOS click-through, Share Measurements): a tap on the page
    // behind a sheet closes it; More and Share both open from this tab.
    for (final action in <String>['Share', 'More']) {
      testWidgets('$action opens a sheet a tap behind it closes', (
        tester,
      ) async {
        await boot(tester);
        await tester.tap(iconAction(action));
        await tester.pumpAndSettle();
        final title = find.text(
          action == 'Share' ? 'Share Measurements' : 'More',
        );
        expect(title, findsOneWidget);

        await tester.tapAt(const Offset(200, 300));
        await tester.pumpAndSettle();
        expect(title, findsNothing);
      });
    }

    testWidgets('mounts your own 3D body in the stage', (tester) async {
      await boot(tester, portrait: PortraitRepositoryFake());
      await tester.tap(find.text('3D'));
      await tester.pumpAndSettle();
      expect(find.byType(Body3D), findsOneWidget);
      expect(find.byKey(const Key('surface')), findsOneWidget);
      expect(
        tester.getSize(find.byType(BodyViewer3D)).height,
        greaterThan(200),
      );
    });

    testWidgets('with no measurements it is the empty state with Measure '
        'Now', (tester) async {
      await boot(tester, empty: true);
      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.text('Measure Now'), findsOneWidget);
      expect(find.text('Your Measurements'), findsNothing);
    });

    testWidgets('the first scan opens "Take Your Measurements", not Retake', (
      tester,
    ) async {
      await boot(tester, empty: true);
      await tester.tap(find.text('Measure Now'));
      await tester.pumpAndSettle();
      expect(find.text('Take Your Measurements'), findsOneWidget);
      expect(find.text('Retake Your Measurements'), findsNothing);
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
      await tester.tap(find.text('Request This Outfit').last);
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
      await tester.tap(find.text('Request This Outfit').last);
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

/// A body that draws at once: the rings stand only over a drawn body.
class _DrawnSurface extends StatefulWidget {
  const _DrawnSurface({required this.spec, super.key});

  final BodyViewerSurfaceSpec spec;

  @override
  State<_DrawnSurface> createState() => _DrawnSurfaceState();
}

class _DrawnSurfaceState extends State<_DrawnSurface> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.spec.onLoaded();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
