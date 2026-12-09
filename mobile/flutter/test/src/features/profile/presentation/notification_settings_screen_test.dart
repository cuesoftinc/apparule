import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/notification_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/pump_variant.dart';

/// B7 Notifications sub-screen (562:21503): the seven toggles as flat icon
/// rows under section heads, persisting through the account repository.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  testWidgets('renders the seven per-event toggles in their seeded '
      'states + the always-sent footer', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repository = ProfileRepositoryFake(now: () => pinned);
    await tester.pumpApp(
      const NotificationSettingsScreen(),
      profileRepository: repository,
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppSwitch), findsNWidgets(7));
    expect(find.text('Quotes and Order Status'), findsOneWidget);
    expect(find.text('New Requests (Designers)'), findsOneWidget);
    expect(find.text('Likes and Comments'), findsOneWidget);
    expect(find.text('New Followers'), findsOneWidget);
    expect(find.text('Fresh Outfits from People You Follow'), findsOneWidget);
    expect(find.text('Measurement Freshness Reminders'), findsOneWidget);
    expect(find.text('Email Digest'), findsOneWidget);
    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('Updates'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(
      find.text(
        'Payment receipts and delivery confirmations are '
        'always sent.',
      ),
      findsOneWidget,
    );

    // Seeded states (rows in Figma order): new-followers + email-digest
    // start off.
    final switches = tester
        .widgetList<AppSwitch>(find.byType(AppSwitch))
        .toList();
    expect(switches.map((s) => s.value), <bool>[
      true, false, true, true, true, true, false, //
    ]);

    // Toggling persists through the repository (MI-18 optimistic).
    await tester.tap(find.byType(AppSwitch).at(6));
    await tester.pumpAndSettle();
    expect((await repository.me())!.notificationPrefs.emailDigest, isTrue);
  });

  group('Notification settings in every variant', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        await tester.pumpVariant(
          const NotificationSettingsScreen(),
          variant,
          profileRepository: ProfileRepositoryFake(now: () => pinned),
        );
        final colors = variant.mode == ThemeMode.dark
            ? AppColors.dark
            : AppColors.light;

        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          colors.bgSurface,
        );
        expect(find.byType(AppSwitch), findsNWidgets(7));
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await tester.pumpApp(
      const NotificationSettingsScreen(),
      profileRepository: ProfileRepositoryFake(now: () => pinned),
    );
    await tester.pumpAndSettle();
    await expectContentClearOfTopInsets(tester);
  });
}
