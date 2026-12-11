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

}

/// A deletion request that stays pending until [fail] refuses it.
class _HeldDeletion extends ProfileRepositoryFake {
  final Completer<Profile> _held = Completer<Profile>();

  void fail() => _held.completeError(StateError('open orders'));

  @override
  Future<Profile> requestDeletion() => _held.future;
}
