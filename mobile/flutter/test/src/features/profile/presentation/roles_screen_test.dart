import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/features/profile/data/roles_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/roles_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

void main() {
  void phone(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  const adult = SignedInViewer(
    id: 'a',
    username: 'a',
    displayName: 'A',
    isAdult: true,
  );
  const minor = SignedInViewer(id: 'm', username: 'm', displayName: 'M');

  testWidgets('an adult switches Organiser and Model on and off', (
    tester,
  ) async {
    phone(tester);
    final roles = RolesRepositoryFake();
    await tester.pumpApp(
      const RolesScreen(),
      reducedMotion: true,
      rolesRepository: roles,
      signedInViewer: adult,
    );
    await tester.pumpAndSettle();

    expect(find.text('Account Roles'), findsWidgets);
    expect(find.text('Edit Model Profile'), findsNothing);

    await tester.tap(find.byType(AppSwitch).at(1));
    await tester.pumpAndSettle();
    expect(await roles.roles(), <String>{modelRole});
    expect(find.text('Edit Model Profile'), findsOneWidget);
    expect(find.text('Bookings'), findsOneWidget);

    await tester.tap(find.byType(AppSwitch).at(0));
    await tester.pumpAndSettle();
    expect(await roles.roles(), <String>{modelRole, organiserRole});

    await tester.tap(find.byType(AppSwitch).at(1));
    await tester.pumpAndSettle();
    expect(await roles.roles(), <String>{organiserRole});
    expect(find.text('Edit Model Profile'), findsNothing);
  });

  testWidgets('a minor sees the quiet reason and can still be a model', (
    tester,
  ) async {
    phone(tester);
    final roles = RolesRepositoryFake(isAdult: () => false);
    await tester.pumpApp(
      const RolesScreen(),
      reducedMotion: true,
      rolesRepository: roles,
      signedInViewer: minor,
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Organiser accounts are for people aged 18 and over.'),
      findsOneWidget,
    );
    expect(find.byType(AppSwitch), findsOneWidget);

    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();
    expect(await roles.roles(), <String>{modelRole});
  });

  testWidgets('a refused switch toasts and leaves the role off', (
    tester,
  ) async {
    phone(tester);
    final roles = RolesRepositoryFake()..failNext = StateError('offline');
    await tester.pumpApp(
      const RolesScreen(),
      reducedMotion: true,
      rolesRepository: roles,
      signedInViewer: adult,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppSwitch).at(1));
    await tester.pumpAndSettle();

    expect(find.text('Couldn’t change that role. Try again.'), findsOneWidget);
    expect(await roles.roles(), isEmpty);
  });
}
