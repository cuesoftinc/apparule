import 'dart:async';

import 'package:apparule/src/core/support_link.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/delete_account_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/pump_variant.dart';

/// A profile read that never answers (Loading) or fails (Error).
class _SlowProfiles extends ProfileRepositoryFake {
  _SlowProfiles({this.fail = false});

  final bool fail;
  final Completer<Profile?> never = Completer<Profile?>();

  @override
  Future<Profile?> me() =>
      fail ? Future<Profile?>.error(Exception('offline')) : never.future;
}

/// Settings · Delete Account — Figma 68:870 / 70:919 (iOS Light / Dark) and
/// 69:912 / 70:2626 (Android Light / Dark).
void main() {
  group('Delete Account in every variant', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        await tester.pumpVariant(const DeleteAccountScreen(), variant);
        final ios = variant.platform == TargetPlatform.iOS;
        final dark = variant.mode == ThemeMode.dark;
        final colors = dark ? AppColors.dark : AppColors.light;

        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          colors.bgGround,
        );

        // Copy and case exactly as the frame.
        for (final text in <String>[
          'Delete Account',
          // A Figma string: one line keeps it greppable against the frame.
          // ignore: lines_longer_than_80_chars
          'Your account is deleted after 30 days, and signing in before then cancels it.',
          'What Gets Deleted',
          // The words of web/src/lib/account-deletion.ts, which the sweep holds true.
          'Profile and sign-in',
          // The shared deletion words: one line keeps them greppable.
          // ignore: lines_longer_than_80_chars
          'Your name, email, photo and bio, and your linked Apple or Google account.',
          'Photos and measurements',
          'Body photos, measurements and your 3D body model.',
          'Posts and activity',
          'Posts, stories, likes, saves, comments and who you follow.',
          'Messages you sent',
          'Their words and photos are erased from every chat.',
          'What Is Kept',
          // The shared kept note: one line keeps it greppable.
          // ignore: lines_longer_than_80_chars
          'Orders, payments, payouts and sponsored post charges stay as records for as long as the law requires, without your address or measurements. On those records your account is an anonymous Deleted user. An order’s messages stay until 30 days after it closes. Reports others made about you stay as safety records, keeping your name, what they name and their evidence for no more than 30 days from the report. Server logs last up to 30 days, and deleted files stay in a recovery copy for up to 7 more days.',
          'Read the Account Deletion Page',
          'Delete My Account',
          'Keep My Account',
        ]) {
          expect(find.text(text), findsOneWidget, reason: text);
        }
        expect(find.byType(AppInfoRow), findsNWidgets(4));

        // The iOS header carries the back chevron, Android a plain back arrow.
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

        // 44 px faces in the floating action bar, in 48 px touch slots.
        final deleteButton = find.widgetWithText(Button, 'Delete My Account');
        expect(tester.getSize(deleteButton).height, 48);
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
      });
    }
  });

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
    await tester.tap(find.text('Delete My Account'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Type DELETE below'), findsOneWidget);
  });

  group('while the account loads (693:24952)', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        await tester.pumpVariant(
          const DeleteAccountScreen(),
          variant,
          profileRepository: _SlowProfiles(),
          reducedMotion: true,
        );
        // Four skeleton rows replace the list; Delete is off, Keep stays.
        expect(find.byType(Skeleton), findsNWidgets(8));
        expect(find.byType(AppInfoRow), findsNothing);
        expect(find.text('What Gets Deleted'), findsOneWidget);
        expect(
          tester
              .widget<Button>(find.widgetWithText(Button, 'Delete My Account'))
              .onPressed,
          isNull,
        );
        expect(find.text('Keep My Account'), findsOneWidget);
      });
    }
  });

  group('when the account cannot load (693:25026)', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        await tester.pumpVariant(
          const DeleteAccountScreen(),
          variant,
          profileRepository: _SlowProfiles(fail: true),
        );
        expect(find.text('Couldn’t load your account'), findsOneWidget);
        expect(
          find.text('Check your connection and try again.'),
          findsOneWidget,
        );
        expect(find.text('Try Again'), findsOneWidget);
        // Only Keep is left: nothing to delete can be armed.
        expect(find.text('Delete My Account'), findsNothing);
        expect(find.text('Keep My Account'), findsOneWidget);
      });
    }
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await tester.pumpApp(const DeleteAccountScreen());
    await tester.pumpAndSettle();
    await expectContentClearOfTopInsets(tester);
  });
}
