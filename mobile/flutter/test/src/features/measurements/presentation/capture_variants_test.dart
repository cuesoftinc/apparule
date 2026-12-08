import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/features/measurements/presentation/measurements_view.dart';
import 'package:apparule/src/features/measurements/presentation/photo_check_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/in_memory_persistence.dart';

/// The capture screens in the four variants Figma draws: Light and Dark on
/// iOS and Android (the header, back control and large-title nav differ).
void main() {
  const variants = <(Brightness, TargetPlatform)>[
    (Brightness.light, TargetPlatform.iOS),
    (Brightness.light, TargetPlatform.android),
    (Brightness.dark, TargetPlatform.iOS),
    (Brightness.dark, TargetPlatform.android),
  ];

  // The bundled faces, so layout is measured with the real glyph widths and
  // not the test font's square em.
  setUpAll(() async {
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
    for (final MapEntry(:key, :value) in faces.entries) {
      final loader = FontLoader(key);
      for (final asset in value) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }
  });

  Future<void> pumpVariant(
    WidgetTester tester,
    Widget child,
    Brightness brightness,
    TargetPlatform platform,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final base = brightness == Brightness.dark
        ? AppTheme.dark()
        : AppTheme.light();
    await tester.pumpWidget(
      ProviderScope(
        overrides: fakeRepositoryOverrides(
          persistenceService: InMemoryPersistenceService(),
        ),
        child: MaterialApp(
          theme: base.copyWith(platform: platform),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: child,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  AppColors tokens(Brightness brightness) =>
      brightness == Brightness.dark ? AppColors.dark : AppColors.light;

  IconData backGlyph(TargetPlatform platform) => platform == TargetPlatform.iOS
      ? AppIcons.chevronLeft
      : AppIcons.arrowBack;

  for (final (brightness, platform) in variants) {
    final name = '${brightness.name} · ${platform.name}';

    group(name, () {
      testWidgets('capture viewfinder', (tester) async {
        await pumpVariant(tester, const CaptureScreen(), brightness, platform);

        expect(tester.takeException(), isNull);
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          tokens(brightness).bgGround,
        );
        expect(find.byIcon(backGlyph(platform)), findsOneWidget);
        expect(find.text('Body Capture'), findsOneWidget);
        expect(find.text('Help'), findsOneWidget);
        expect(find.text('Step 1 of 2 · Front Photo'), findsOneWidget);
        expect(find.text('Timer 5s'), findsOneWidget);
        expect(find.bySemanticsLabel('Take Photo'), findsOneWidget);
        expect(find.text('Your Height'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('photo check, one fix on the side photo', (tester) async {
        await pumpVariant(
          tester,
          Scaffold(
            body: SafeArea(
              child: PhotoCheckView(
                code: QcFailCode.armsPosition,
                pose: CapturePose.side,
                onBack: () {},
                onHelp: () {},
                onRetake: () {},
                onEnterManually: () {},
              ),
            ),
          ),
          brightness,
          platform,
        );

        expect(tester.takeException(), isNull);
        expect(find.text('One Small Fix Needed'), findsOneWidget);
        expect(find.text('Retake Side Photo'), findsOneWidget);
        expect(find.text('Enter Manually Instead'), findsOneWidget);
        expect(find.byIcon(backGlyph(platform)), findsOneWidget);
        // One bar title on both platforms: the heading; no small title.
        expect(find.text('Photo Check'), findsNothing);
      });

      testWidgets('photo check, both photos refused', (tester) async {
        await pumpVariant(
          tester,
          Scaffold(
            body: SafeArea(
              child: PhotoCheckView(
                code: QcFailCode.notMeasurable,
                pose: CapturePose.front,
                onBack: () {},
                onHelp: () {},
                onRetake: () {},
                onEnterManually: () {},
              ),
            ),
          ),
          brightness,
          platform,
        );

        expect(tester.takeException(), isNull);
        expect(find.text('Retake Both Photos'), findsOneWidget);
        expect(find.text('One Small Fix Needed'), findsNothing);
      });

      testWidgets('photo check, the safety check refused the side photo', (
        tester,
      ) async {
        // The gateway's own sentence, worded apart from the chip's copy so
        // the test sees which one is shown.
        const sentence =
            'This photo can’t be used. It may show nudity. Retake it in '
            'fitted clothes.';
        await pumpVariant(
          tester,
          Scaffold(
            body: SafeArea(
              child: PhotoCheckView(
                code: QcFailCode.refusedUnsafe,
                pose: CapturePose.side,
                message: sentence,
                onBack: () {},
                onHelp: () {},
                onRetake: () {},
                onEnterManually: () {},
              ),
            ),
          ),
          brightness,
          platform,
        );

        expect(tester.takeException(), isNull);
        expect(find.text('It didn’t pass the safety check'), findsOneWidget);
        expect(find.text(sentence), findsOneWidget);
        // The gateway refused before the quality check: nothing passed it.
        expect(find.text('All Checks Passed'), findsNothing);
        expect(find.textContaining('perfect'), findsNothing);
        expect(find.text('Whole body in frame'), findsNothing);
        expect(find.text('Even light, no harsh shadows'), findsNothing);
        expect(find.text('Plain background'), findsNothing);
        expect(find.text('Not Checked Yet'), findsOneWidget);
        expect(
          find.text(
            'Retake the side photo. We check both photos for quality once it '
            'can be used.',
          ),
          findsOneWidget,
        );
        expect(find.text('Retake Side Photo'), findsOneWidget);
        expect(find.text('Enter Manually Instead'), findsOneWidget);
      });

      testWidgets('photo check, an unreadable side photo claims no pass', (
        tester,
      ) async {
        await pumpVariant(
          tester,
          Scaffold(
            body: SafeArea(
              child: PhotoCheckView(
                code: QcFailCode.undecodableImage,
                pose: CapturePose.side,
                onBack: () {},
                onHelp: () {},
                onRetake: () {},
                onEnterManually: () {},
              ),
            ),
          ),
          brightness,
          platform,
        );
        expect(find.text('All Checks Passed'), findsNothing);
        expect(find.text('Whole body in frame'), findsNothing);
        expect(find.textContaining('perfect'), findsNothing);
      });

      testWidgets('measurements list with a Verify row and a chevron per row', (
        tester,
      ) async {
        await pumpVariant(
          tester,
          Scaffold(
            body: SafeArea(
              child: MeasurementsView(
                title: 'Measurements',
                eyebrow: 'From Your 2 Photos',
                heading: 'Your Measurements',
                onBack: () {},
                trailingLabel: 'History',
                onTrailing: () {},
                entries: <MeasurementEntry>[
                  (
                    name: 'shoulder',
                    valueCm: 42.7,
                    verify: false,
                    onTap: () {},
                  ),
                  (name: 'waist', valueCm: 71.2, verify: true, onTap: () {}),
                ],
              ),
            ),
          ),
          brightness,
          platform,
        );

        expect(tester.takeException(), isNull);
        expect(find.text('Your Measurements'), findsOneWidget);
        expect(find.text('Shoulder'), findsOneWidget);
        expect(find.text('16.8 in'), findsOneWidget);
        expect(find.byIcon(AppIcons.chevronRight), findsNWidgets(2));
        expect(find.text('in'), findsOneWidget);
        expect(find.text('cm'), findsOneWidget);
        expect(find.byIcon(backGlyph(platform)), findsOneWidget);
      });
    });
  }
}
