import 'package:apparule/src/core/support_link.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/profile/presentation/delete_account_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_variant.dart';

/// Settings · Delete Account — Figma 68:870 / 70:919 (iOS Light / Dark) and
/// 69:912 / 70:2626 (Android Light / Dark).
void main() {
  testWidgets('Read the Account Deletion Page opens the kept list', (
    tester,
  ) async {
    final opened = <Object?>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      opened.add((call.arguments as Map<Object?, Object?>)['url']);
      return true;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await tester.pumpVariant(
      const DeleteAccountScreen(),
      kScreenVariants.first,
    );
    final link = find.widgetWithText(Button, 'Read the Account Deletion Page');
    expect(tester.widget<Button>(link).kind, ButtonKind.ghost);
    await tester.ensureVisible(link);
    // The page runs under the floating bar: scroll the link clear of it.
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();

    expect(opened, <Object?>[kDeleteAccountKeptUrl]);
    expect(
      kDeleteAccountKeptUrl,
      'https://apparule.cuesoft.io/delete-account#kept-heading',
    );
  });

  testWidgets('Delete My Account opens the typed confirm step', (tester) async {
    await tester.pumpVariant(
      const DeleteAccountScreen(),
      kScreenVariants.first,
    );
    await tester.ensureVisible(find.text('Delete My Account'));
    await tester.tap(find.text('Delete My Account'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Type DELETE below'), findsOneWidget);
  });
}
