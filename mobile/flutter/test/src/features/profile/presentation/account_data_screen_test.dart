import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/profile/data/profile_repository_api.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/account_data_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/recording_dio.dart';

/// B7 Account & data (207:7182) + the delete ladder (207:7204):
/// export-first, quiet-danger arming, the typed-confirm gate, and the
/// honest deletion-pending mutation.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Future<ProfileRepositoryFake> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repository = ProfileRepositoryFake(now: () => pinned);
    await tester.pumpApp(
      const AccountDataScreen(),
      profileRepository: repository,
    );
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('renders identity, export-first and the danger zone', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Signed in with Google'), findsOneWidget);
    expect(find.text('kiki.adeyemi@example.com'), findsOneWidget);
    expect(find.text('Download my data'), findsOneWidget);
    expect(
      find.text(
        'Measurements, sessions, posts and orders as JSON — '
        "we'll email a link within 24 hours.",
      ),
      findsOneWidget,
    );
    expect(find.text('Danger zone'), findsOneWidget);
    expect(find.text('Delete account & all data'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);

    // The row-level rung is quiet-danger, never filled destructive.
    final deleteButton = tester.widget<Button>(
      find.widgetWithText(Button, 'Delete account & all data'),
    );
    expect(deleteButton.kind, ButtonKind.quietDanger);
  });

  group('the sign-in line names the real method', () {
    Future<void> pumpMethod(WidgetTester tester, Object? method) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final rig = RecordingDio(
        (options, body) => jsonReply(200, <String, Object?>{
          'id': 'acct-1',
          'email': 'grace@example.com',
          'username': 'grace',
          'display_name': 'Grace',
          'sign_in_method': ?method,
        }),
      );
      await tester.pumpApp(
        const AccountDataScreen(),
        profileRepository: ProfileRepositoryApi(dio: rig.dio),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('an email code account is not called Google', (tester) async {
      await pumpMethod(tester, 'email');

      expect(find.text('Signed in with an email code'), findsOneWidget);
      expect(find.text('Signed in with Google'), findsNothing);
      expect(find.text('grace@example.com'), findsOneWidget);
    });

    testWidgets('a Google account says Google', (tester) async {
      await pumpMethod(tester, 'google');

      expect(find.text('Signed in with Google'), findsOneWidget);
    });

    testWidgets('an Apple account says Apple', (tester) async {
      await pumpMethod(tester, 'apple');

      expect(find.text('Signed in with Apple'), findsOneWidget);
      expect(find.text('Signed in with Google'), findsNothing);
    });

    testWidgets('an unnamed method claims none', (tester) async {
      await pumpMethod(tester, null);

      expect(find.text('Signed in'), findsOneWidget);
      expect(find.text('Signed in with Google'), findsNothing);
    });
  });

  testWidgets('export confirms with the email-a-link snack', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Download my data'));
    await tester.pumpAndSettle();
    expect(
      find.text("Export requested — we'll email a link within 24 hours."),
      findsOneWidget,
    );
  });

  testWidgets('the delete flow: Delete Account, then the typed confirm; '
      'confirming flips deletion-pending', (tester) async {
    final repository = await pump(tester);

    await tester.tap(find.text('Delete account & all data'));
    await tester.pumpAndSettle();
    expect(find.text('What Gets Deleted'), findsOneWidget);
    expect(find.text('Export everything first'), findsOneWidget);

    await tester.tap(find.text('Delete My Account'));
    await tester.pumpAndSettle();
    expect(find.text('Are You Sure?'), findsOneWidget);

    // The confirm arms only on the typed keyword.
    Button confirm() =>
        tester.widget<Button>(find.widgetWithText(Button, 'Delete My Account'));
    expect(confirm().onPressed, isNull);
    await tester.enterText(find.byType(EditableText), 'DELETE');
    await tester.pumpAndSettle();
    expect(confirm().onPressed, isNotNull);

    await tester.tap(find.text('Delete My Account'));
    await tester.pumpAndSettle();

    expect((await repository.me())!.deletionPending, isTrue);
    // The screen re-renders pending: banner + disarmed danger row.
    expect(find.textContaining('Account deletion requested'), findsOneWidget);
    final dangerRow = tester.widget<Button>(
      find.widgetWithText(Button, 'Delete account & all data'),
    );
    expect(dangerRow.onPressed, isNull);
  });

  testWidgets('keep and the export hatch leave the account intact', (
    tester,
  ) async {
    final repository = await pump(tester);

    await tester.tap(find.text('Delete account & all data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep My Account'));
    await tester.pumpAndSettle();
    expect((await repository.me())!.deletionPending, isFalse);
    expect(find.text('Delete account & all data'), findsOneWidget);

    // Keep on the confirm step ends the whole flow.
    await tester.tap(find.text('Delete account & all data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete My Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep My Account'));
    await tester.pumpAndSettle();
    expect((await repository.me())!.deletionPending, isFalse);
    expect(find.text('Delete account & all data'), findsOneWidget);

    await tester.tap(find.text('Delete account & all data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export everything first'));
    await tester.pumpAndSettle();
    expect((await repository.me())!.deletionPending, isFalse);
    expect(
      find.text("Export requested — we'll email a link within 24 hours."),
      findsOneWidget,
    );
  });

  testWidgets('back from the confirm step returns to Delete Account', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Delete account & all data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete My Account'));
    await tester.pumpAndSettle();
    expect(find.text('Are You Sure?'), findsOneWidget);

    await tester.tap(find.byIcon(AppIcons.arrowBack));
    await tester.pumpAndSettle();
    expect(find.text('What Gets Deleted'), findsOneWidget);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await pump(tester);
    await expectContentClearOfTopInsets(tester);
  });
}
