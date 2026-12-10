import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/features/measurements/presentation/capture_state_page.dart';
import 'package:apparule/src/features/measurements/presentation/guide_screen.dart';
import 'package:apparule/src/features/measurements/presentation/photo_check_screen.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/in_memory_persistence.dart';

class _Target extends ClientTargetNotifier {
  _Target(this.target);

  final ClientTarget? target;

  @override
  ClientTarget? build() => target;
}

/// A designer capturing for a client: every capture screen names the client
/// (their first name or "their"), and a person's own capture reads as before.
void main() {
  const zainab = ClientTarget(
    clientId: 'c1',
    name: 'Zainab Bello',
    template: MeasurementTemplate.women,
  );

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    ClientTarget? target,
  }) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...fakeRepositoryOverrides(
            persistenceService: InMemoryPersistenceService(),
          ),
          clientTargetProvider.overrideWith(() => _Target(target)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: child,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('the guide names the client', (tester) async {
    await pump(tester, const CaptureGuideScreen(), target: zainab);
    expect(
      find.textContaining('How to take Zainab’s body measurement'),
      findsOneWidget,
    );
    expect(find.textContaining('your'), findsNothing);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Have Zainab wear fitted clothes'), findsOne);
    expect(find.textContaining('Keep Zainab’s clothes on'), findsOneWidget);
    expect(find.textContaining('your'), findsNothing);
  });

  testWidgets('a person’s own guide is unchanged', (tester) async {
    await pump(tester, const CaptureGuideScreen());
    expect(find.textContaining('How to take your body measurement'), findsOne);
  });

  testWidgets('the compact height row names the client', (tester) async {
    await pump(tester, const CaptureScreen(), target: zainab);
    expect(find.text('Zainab’s Height'), findsOneWidget);
    expect(find.text('Your Height'), findsNothing);
  });

  testWidgets('a person’s own height row says Your Height', (tester) async {
    await pump(tester, const CaptureScreen());
    expect(find.text('Your Height'), findsOneWidget);
  });

  for (final problem in <CaptureProblem>[
    CaptureProblem.network,
    CaptureProblem.measuring,
    CaptureProblem.resultsUnreachable,
    CaptureProblem.server,
    CaptureProblem.safetyUnavailable,
    CaptureProblem.uploadsPaused,
  ]) {
    testWidgets('the ${problem.name} notice names the client', (tester) async {
      await pump(
        tester,
        Builder(
          builder: (context) => CaptureStatePage.problem(
            context,
            problem: problem,
            clientName: 'Zainab',
            onRetry: () {},
            onEnterManually: () {},
            onBack: () {},
          ),
        ),
      );
      expect(find.textContaining('Zainab'), findsWidgets);
      // "your connection" is the designer's own; nothing else is "your".
      for (final own in <String>['photos', 'results', 'measurements']) {
        expect(find.textContaining('your $own'), findsNothing);
        expect(find.textContaining('Your $own'), findsNothing);
      }
    });
  }

  testWidgets('the photo check names the client', (tester) async {
    await pump(
      tester,
      Scaffold(
        body: PhotoCheckView(
          code: QcFailCode.armsPosition,
          pose: CapturePose.side,
          clientName: 'Zainab',
          onBack: () {},
          onHelp: () {},
          onRetake: () {},
          onEnterManually: () {},
        ),
      ),
    );
    expect(find.textContaining('Zainab’s front photo is perfect'), findsOne);
    expect(find.text('Arms are hiding Zainab’s waist line'), findsOneWidget);
    expect(find.textContaining('your'), findsNothing);
    expect(find.textContaining('Your'), findsNothing);
  });
}
