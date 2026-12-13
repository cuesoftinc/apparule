import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/account_data_screen.dart';
import 'package:apparule/src/features/profile/presentation/privacy_settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_split.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// The Privacy and Consent row of Account and Data opens Privacy in the
/// detail pane on an expanded window, and never stacks a second Settings
/// split over the first.
Future<void> _open(WidgetTester tester, Size size) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  routerOf(tester).go('/settings');
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('on the panes the row takes the detail pane', (tester) async {
    await _open(tester, const Size(1133, 744));
    expect(find.byType(SettingsSplit), findsOneWidget);
    expect(find.byType(AccountDataScreen), findsOneWidget);

    await tester.tap(find.text('Privacy and Consent'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsSplit), findsOneWidget);
    expect(find.byType(PrivacySettingsScreen), findsOneWidget);
    expect(find.byType(AccountDataScreen), findsNothing);
  });

  testWidgets('on a phone the row pushes the Privacy page', (tester) async {
    await _open(tester, const Size(390, 844));
    routerOf(tester).go('/settings/account');
    await tester.pumpAndSettle();
    expect(find.byType(AccountDataScreen), findsOneWidget);

    await tester.tap(find.text('Privacy and Consent'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsSplit), findsNothing);
    expect(find.byType(PrivacySettingsScreen), findsOneWidget);
  });
}
