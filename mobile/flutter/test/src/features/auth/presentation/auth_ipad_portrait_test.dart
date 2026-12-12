import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/presentation/email_code_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';

/// The sign-in steps on an iPad mini held upright (744 pt).
void main() {
  void ipad(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(744, 1133)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.view.resetViewInsets);
  }

  Future<void> boot(WidgetTester tester) => pumpBootedApp(
    tester,
    reducedMotion: true,
    preferences: <String, Object>{
      AgeConsentRepositoryFake.doneKeyFor(AuthRepositoryFake.seedSession.uid):
          false,
    },
  );

  testWidgets('Continue stays above the keyboard once the email is typed', (
    tester,
  ) async {
    ipad(tester);
    await boot(tester);

    tester.view.viewInsets = const FakeViewPadding(bottom: 420);
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'grace@example.com');
    await tester.pumpAndSettle();

    final continueBottom = tester.getBottomLeft(find.text('Continue')).dy;
    expect(continueBottom, lessThanOrEqualTo(1133 - 420));
  });

  testWidgets('the code step reads in one column, whole address shown', (
    tester,
  ) async {
    ipad(tester);
    await boot(tester);
    await tester.enterText(find.byType(TextField), 'grace@example.com');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.byType(EmailCodeScreen), findsOneWidget);
    final lead = find.textContaining('We sent');
    expect(lead, findsOneWidget);
    expect(tester.getSize(lead).width, greaterThan(400));
    expect(find.byType(Button), findsWidgets);
  });
}
