import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/features/profile/presentation/delete_account_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/pump_variant.dart';

/// Settings · Delete Account — Figma 68:870 / 70:919 (iOS Light / Dark) and
/// 69:912 / 70:2626 (Android Light / Dark).
void main() {
  group('Delete Account in every variant', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        var exported = 0;
        await tester.pumpVariant(
          DeleteAccountScreen(onExport: () => exported++),
          variant,
        );
        final ios = variant.platform == TargetPlatform.iOS;
        final dark = variant.mode == ThemeMode.dark;
        final colors = dark ? AppColors.dark : AppColors.light;

        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          colors.bgGround,
        );

        // Copy and case exactly as the frame.
        for (final text in <String>[
          'Account',
          'Delete Account',
          // A Figma string: one line keeps it greppable against the frame.
          // ignore: lines_longer_than_80_chars
          'Your account is deleted after 30 days, and signing in before then cancels it.',
          'What Gets Deleted',
          'Profile and sign-in',
          'Your name, email and linked Apple or Google account.',
          'Photos and measurements',
          'Body photos, measurements and your 3D body model.',
          'Saved looks and activity',
          'Likes, saves, comments and who you follow.',
          'Wish list and cart',
          'Items you saved to order later.',
          'Records of paid orders may be kept where the law requires it.',
          'Delete My Account',
          'Keep My Account',
        ]) {
          expect(find.text(text), findsOneWidget, reason: text);
        }
        expect(find.byType(AppInfoRow), findsNWidgets(4));

        // The iOS header carries the back chevron and a centred "Settings";
        // Android a plain back arrow and no title.
        expect(
          find.byIcon(AppIcons.chevronLeft),
          ios ? findsOneWidget : findsNothing,
        );
        expect(
          find.byIcon(AppIcons.arrowBack),
          ios ? findsNothing : findsOneWidget,
        );
        // One bar title on both platforms: the heading; no small parent title.
        expect(find.text('Settings'), findsNothing);

        // 52 px rounded buttons on iOS, 44 px pills on Android.
        final deleteButton = find.widgetWithText(Button, 'Delete My Account');
        expect(tester.getSize(deleteButton).height, ios ? 52 : 44);
        expect(
          tester.widget<Button>(deleteButton).kind,
          ButtonKind.destructive,
        );
        expect(
          tester
              .widget<Button>(find.widgetWithText(Button, 'Keep My Account'))
              .kind,
          ButtonKind.secondary,
        );

        // The export escape hatch survives.
        await tester.tap(find.text('Export Everything First'));
        await tester.pumpAndSettle();
        expect(exported, 1);
      });
    }
  });

  testWidgets('Delete My Account opens the typed confirm step', (tester) async {
    await tester.pumpVariant(
      DeleteAccountScreen(onExport: () {}),
      kScreenVariants.first,
    );
    await tester.tap(find.text('Delete My Account'));
    await tester.pumpAndSettle();

    expect(find.text('Are You Sure?'), findsOneWidget);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await tester.pumpApp(DeleteAccountScreen(onExport: () {}));
    await tester.pumpAndSettle();
    await expectContentClearOfTopInsets(tester);
  });
}
