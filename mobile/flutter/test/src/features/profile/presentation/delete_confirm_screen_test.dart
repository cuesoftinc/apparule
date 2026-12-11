import 'dart:async';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/loading_state.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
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
          'Delete Account',
          // A Figma string: one line keeps it greppable against the frame.
          // ignore: lines_longer_than_80_chars
          'Are you sure? Type DELETE below to confirm. You will be signed out everywhere.',
          'Confirmation',
          'You have 30 days to change your mind.',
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

        // The field is focused: the Input focus state of the frame.
        final field = tester.widget<EditableText>(find.byType(EditableText));
        expect(field.focusNode.hasFocus, isTrue);
        expect(
          tester
              .getSize(find.widgetWithText(Button, 'Delete My Account'))
              .height,
          48,
          reason: 'a 44 px face in a 48 px touch slot of the floating bar',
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

  testWidgets('the confirm shows Deleting your account while it waits and '
      'the error under the input when it fails', (tester) async {
    final repository = _HeldDeletion();
    await tester.pumpVariant(
      const DeleteConfirmScreen(),
      kScreenVariants.first,
      profileRepository: repository,
    );
    await tester.enterText(find.byType(EditableText), 'DELETE');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete My Account'));
    await tester.pump();
    expect(find.byType(LoadingState), findsOneWidget);
    expect(find.text('Deleting your account'), findsOneWidget);
    expect(deleteButton(tester).onPressed, isNull);

    repository.fail();
    await tester.pumpAndSettle();
    expect(find.byType(LoadingState), findsNothing);
    expect(
      find.text('Couldn’t delete your account. Try again.'),
      findsOneWidget,
    );
    // The typed form survives and the confirm is armed again.
    expect(find.text('DELETE'), findsOneWidget);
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

/// A deletion request that stays pending until [fail] refuses it.
class _HeldDeletion extends ProfileRepositoryFake {
  final Completer<Profile> _held = Completer<Profile>();

  void fail() => _held.completeError(StateError('open orders'));

  @override
  Future<Profile> requestDeletion() => _held.future;
}
