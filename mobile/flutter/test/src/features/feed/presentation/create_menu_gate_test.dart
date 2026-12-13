import 'dart:async';

import 'package:apparule/src/features/feed/presentation/social_sheets.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

Future<void> _openMenu(
  WidgetTester tester, {
  required bool designer,
  required bool adult,
  bool staff = false,
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    Builder(
      builder: (context) => TextButton(
        onPressed: () => unawaited(showCreateMenu(context)),
        child: const Text('Open'),
      ),
    ),
    reducedMotion: true,
    signedInViewer: SignedInViewer(
      id: 'acct-ada',
      username: 'ada.okafor',
      displayName: 'Ada Okafor',
      isDesigner: designer,
      isAdult: adult,
      isStaff: staff,
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

/// The Create menu reads the signed-in account: Look and Reel for a designer,
/// and Go Live only where the API lets the account host (live.go: a designer
/// aged 18 and over, or a staff designer of any band).
void main() {
  testWidgets('an adult designer sees Look, Reel and Go Live', (tester) async {
    await _openMenu(tester, designer: true, adult: true);
    expect(find.text('Look'), findsOneWidget);
    expect(find.text('Reel'), findsOneWidget);
    expect(find.text('Go Live'), findsOneWidget);
  });

  testWidgets('a designer under 18 sees Look and Reel but no Go Live', (
    tester,
  ) async {
    await _openMenu(tester, designer: true, adult: false);
    expect(find.text('Look'), findsOneWidget);
    expect(find.text('Reel'), findsOneWidget);
    expect(find.text('Go Live'), findsNothing);
  });

  testWidgets('a staff designer with no adult band still sees Go Live', (
    tester,
  ) async {
    await _openMenu(tester, designer: true, adult: false, staff: true);
    expect(find.text('Go Live'), findsOneWidget);
  });

  testWidgets('a shopper sees Story only', (tester) async {
    await _openMenu(tester, designer: false, adult: true);
    expect(find.text('Story'), findsOneWidget);
    expect(find.text('Look'), findsNothing);
    expect(find.text('Go Live'), findsNothing);
  });
}
