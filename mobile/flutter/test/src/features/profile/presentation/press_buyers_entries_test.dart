import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/profile/data/roles_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/roles_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/pump_app.dart';

const SignedInViewer _adult = SignedInViewer(
  id: 'a',
  username: 'a',
  displayName: 'A',
  isAdult: true,
);

const SignedInViewer _staff = SignedInViewer(
  id: 's',
  username: 'obi.nnamdi',
  displayName: 'Obi',
  isAdult: true,
  isStaff: true,
);

Future<void> _roles(
  WidgetTester tester, {
  required bool on,
  SignedInViewer viewer = _adult,
}) async {
  tester.view
    ..physicalSize = const Size(393, 1800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    const RolesScreen(),
    reducedMotion: true,
    rolesRepository: RolesRepositoryFake(roles: const <String>{'buyer'}),
    signedInViewer: viewer,
    overrides: <Override>[
      capabilitiesAre(Capabilities(pressBuyers: on)),
    ],
  );
  await tester.pumpAndSettle();
}

Future<void> _settings(
  WidgetTester tester, {
  required bool on,
  required SignedInViewer viewer,
}) async {
  tester.view
    ..physicalSize = const Size(390, 2400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await tester.pumpApp(
    const SettingsScreen(),
    signedInViewer: viewer,
    viewerPersona: ViewerPersona.staff,
    overrides: <Override>[
      capabilitiesAre(Capabilities(pressBuyers: on)),
    ],
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the press, buyer and orders rows show where the server says so', (
    tester,
  ) async {
    await _roles(tester, on: true);
    expect(find.text('Press'), findsOneWidget);
    expect(find.text('Buyer'), findsOneWidget);
    expect(find.text('Orders and Samples'), findsOneWidget);
  });

  testWidgets('an older server shows none of them', (tester) async {
    await _roles(tester, on: false);
    expect(find.text('Press'), findsNothing);
    expect(find.text('Buyer'), findsNothing);
    expect(find.text('Wholesale Inquiries'), findsNothing);
    expect(find.text('Orders and Samples'), findsNothing);
    // The rest of Account Roles is untouched.
    expect(find.text('Event Organiser'), findsWidgets);
  });

  testWidgets('staff see the Verification Queue in Settings', (tester) async {
    await _settings(tester, on: true, viewer: _staff);
    expect(find.text('Verification Queue'), findsOneWidget);
  });

  testWidgets('everyone else sees no Verification Queue', (tester) async {
    await _settings(tester, on: true, viewer: _adult);
    expect(find.text('Verification Queue'), findsNothing);
  });

  testWidgets('staff on an older server see no Verification Queue', (
    tester,
  ) async {
    await _settings(tester, on: false, viewer: _staff);
    expect(find.text('Verification Queue'), findsNothing);
  });
}
