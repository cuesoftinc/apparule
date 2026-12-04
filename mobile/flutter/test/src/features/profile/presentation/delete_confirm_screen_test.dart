import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/features/profile/presentation/delete_confirm_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/pump_variant.dart';

/// Settings · Delete Account · Confirm — Figma 68:943 / 70:936 (iOS Light /
/// Dark) and 69:984 / 70:2643 (Android Light / Dark).
void main() {
  Button deleteButton(WidgetTester tester) =>
      tester.widget<Button>(find.widgetWithText(Button, 'Delete My Account'));

  group('Confirm in every variant', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        await tester.pumpVariant(const DeleteConfirmScreen(), variant);
        final ios = variant.platform == TargetPlatform.iOS;
        final colors = variant.mode == ThemeMode.dark
            ? AppColors.dark
            : AppColors.light;

        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          colors.bgGround,
        );
        for (final text in <String>[
          'Final Step',
          'Are You Sure?',
          'Type DELETE below to confirm. You will be signed out everywhere.',
          'Confirmation',
          'You have 30 days to change your mind. Sign in to cancel.',
          'Delete My Account',
          'Keep My Account',
        ]) {
          expect(find.text(text), findsOneWidget, reason: text);
        }
        expect(find.byType(AppTextField), findsOneWidget);
        expect(
          find.byIcon(AppIcons.chevronLeft),
          ios ? findsOneWidget : findsNothing,
        );
        expect(
          find.byIcon(AppIcons.arrowBack),
          ios ? findsNothing : findsOneWidget,
        );
        // iOS shows the previous step's name as the centred title.
        expect(
          find.text('Delete Account'),
          ios ? findsOneWidget : findsNothing,
        );

        // The field is focused: the Input focus state of the frame.
        final field = tester.widget<EditableText>(find.byType(EditableText));
        expect(field.focusNode.hasFocus, isTrue);
        expect(
          tester
              .getSize(find.widgetWithText(Button, 'Delete My Account'))
              .height,
          ios ? 52 : 40,
        );
      });
    }
  });

  testWidgets('only the typed keyword arms the destructive confirm', (
    tester,
  ) async {
    await tester.pumpVariant(
      const DeleteConfirmScreen(),
      kScreenVariants.first,
    );

    expect(deleteButton(tester).onPressed, isNull);
    expect(deleteButton(tester).kind, ButtonKind.destructive);

    await tester.enterText(find.byType(EditableText), 'delete me');
    await tester.pumpAndSettle();
    expect(deleteButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(EditableText), 'DELETE');
    await tester.pumpAndSettle();
    expect(deleteButton(tester).onPressed, isNotNull);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await tester.pumpApp(const DeleteConfirmScreen());
    await tester.pumpAndSettle();
    await expectContentClearOfTopInsets(tester);
  });
}
