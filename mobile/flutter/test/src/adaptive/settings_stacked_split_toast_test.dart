import 'dart:async';

import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/account_data_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// N223: on an expanded window Settings opens on Account and Data in its
/// detail pane, and a Settings route pushed over it (the Vault's "Download
/// my data" link opens /settings/account) builds a second split. The two
/// must not share a page's GlobalKey: a shared key throws a duplicate-key
/// assertion and leaves a deactivated Scaffold registered with the
/// messenger, so the export toast threw "Looking up a deactivated widget's
/// ancestor".
void main() {
  testWidgets('a Settings route over Settings exports and toasts cleanly', (
    tester,
  ) async {
    useWindow(tester, const Size(1133, 744));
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
    expect(tester.takeException(), isNull);

    unawaited(routerOf(tester).push<void>('/settings/account'));
    await tester.pumpAndSettle();
    final pushError = tester.takeException();
    expect(find.byType(AccountDataScreen), findsWidgets);

    await tester.tap(find.text('Download My Data').hitTestable().last);
    await tester.pumpAndSettle();
    final toastError = tester.takeException();

    expect(pushError, isNull, reason: 'stacking the split');
    expect(toastError, isNull, reason: 'the export toast');
    expect(
      find.text('Export requested — we’ll email a link within 24 hours.'),
      findsOneWidget,
    );
  });
}
