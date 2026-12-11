import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/press/presentation/press_profile_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/capabilities_override.dart';
import '../../../helpers/pump_app.dart';

Future<void> _open(
  WidgetTester tester,
  String username, {
  ViewerPersona persona = ViewerPersona.shopper,
  List<Override> overrides = const <Override>[],
}) async {
  tester.view
    ..physicalSize = const Size(393, 1200)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    PressProfileScreen(username: username),
    viewerPersona: persona,
    overrides: overrides,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a verified journalist shows outlet, role and the badge', (
    tester,
  ) async {
    await _open(tester, 'sade.bello');
    expect(find.text('Press Profile'), findsWidgets);
    expect(find.text('Accra Runway Review'), findsOneWidget);
    expect(find.text('Staff writer'), findsOneWidget);
    expect(find.text('Ghana'), findsOneWidget);
    expect(find.widgetWithText(AppBadge, 'Verified Press'), findsOneWidget);
  });

  testWidgets('an unverified journalist shows no badge', (tester) async {
    await _open(tester, 'amara.okafor');
    expect(find.text('Lagos Style Weekly'), findsOneWidget);
    expect(find.widgetWithText(AppBadge, 'Verified Press'), findsNothing);
  });

  testWidgets('the signed-in journalist can read their own public profile', (
    tester,
  ) async {
    await _open(tester, 'chloe.mr', persona: ViewerPersona.press);
    expect(find.text('Lagos Style Weekly'), findsOneWidget);
    expect(find.widgetWithText(AppBadge, 'Verified Press'), findsOneWidget);
  });

  testWidgets('an account with no press role says so', (tester) async {
    await _open(tester, 'temi.adeyemi');
    expect(find.text('This account has no press profile'), findsOneWidget);
  });

  testWidgets('a deployment without press accounts shows no profile', (
    tester,
  ) async {
    await _open(
      tester,
      'sade.bello',
      overrides: <Override>[
        capabilitiesAre(const Capabilities(pressBuyers: false)),
      ],
    );
    expect(find.text('Accra Runway Review'), findsNothing);
  });
}
