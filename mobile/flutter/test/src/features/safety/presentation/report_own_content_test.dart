import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/reduced_motion.dart';

/// Report Comment opens over anyone's comment but the signed-in account's
/// own, which the engine refuses to take a report on.
void main() {
  Future<void> longPress(WidgetTester tester, String author) async {
    disableTestAnimations(tester);
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          safetyRepositoryProvider.overrideWithValue(SafetyRepositoryFake()),
          signedInViewerProvider.overrideWith(
            (ref) async => const SignedInViewer(
              username: 'ada.okafor',
              displayName: 'Ada Okafor',
              isDesigner: false,
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () =>
                      reportComment(context, id: 'c1', author: author),
                  child: const Text('comment'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('comment'));
    await tester.pumpAndSettle();
  }

  testWidgets("the signed-in account's own comment opens nothing", (
    tester,
  ) async {
    await longPress(tester, 'ada.okafor');
    expect(find.text('Report Comment'), findsNothing);
  });

  testWidgets("someone else's comment opens the Report Sheet", (tester) async {
    await longPress(tester, 'temi.adeyemi');
    expect(find.text('Report Comment'), findsWidgets);
  });
}
