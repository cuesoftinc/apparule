import 'dart:async';

import 'package:apparule/src/features/measurements/presentation/create_chooser.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

Future<void> _openCreate(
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
        onPressed: () => unawaited(showCreateChooser(context)),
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

/// Create (the one list every device opens) reads the signed-in account:
/// Post an Outfit, Sketch to 3D and Reel for a designer, and Go Live open
/// only where the API lets the account host (live.go: a designer aged 18
/// and over, or a staff designer of any band); the rest read why not.
void main() {
  testWidgets('an adult designer sees Post, Sketch, Reel and Go Live', (
    tester,
  ) async {
    await _openCreate(tester, designer: true, adult: true);
    expect(find.text('Post an Outfit'), findsOneWidget);
    expect(find.text('Sketch to 3D'), findsOneWidget);
    expect(find.text('Reel'), findsOneWidget);
    expect(find.text('Go Live'), findsOneWidget);
    expect(find.text('Stream to your followers now'), findsOneWidget);
  });

  testWidgets('a designer under 18 reads why Go Live is closed', (
    tester,
  ) async {
    await _openCreate(tester, designer: true, adult: false);
    expect(find.text('Post an Outfit'), findsOneWidget);
    expect(find.text('Reel'), findsOneWidget);
    expect(find.text('Live is for accounts aged 18 and over'), findsOneWidget);
    expect(find.text('Stream to your followers now'), findsNothing);
  });

  testWidgets('a staff designer with no adult band still goes live', (
    tester,
  ) async {
    await _openCreate(tester, designer: true, adult: false, staff: true);
    expect(find.text('Stream to your followers now'), findsOneWidget);
  });

  testWidgets('a shopper sees Story and no designer tools', (tester) async {
    await _openCreate(tester, designer: false, adult: true);
    expect(find.text('Take Measurements'), findsOneWidget);
    expect(find.text('Story'), findsOneWidget);
    expect(find.text('Sketch to 3D'), findsNothing);
    expect(find.text('Reel'), findsNothing);
    expect(find.text('Stream to your followers now'), findsNothing);
  });
}
