import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/presentation/story_viewer_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// Report Story holds the story while the sheet is up, as the viewers sheet
/// does: the item does not play out under the sheet and carry the viewer to
/// the next person (or close it) mid-report. Block from Sent names the
/// author, as every Block does.
void main() {
  testWidgets('the story holds under the Report Sheet and Block names the '
      'author', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const StoryViewerScreen(username: 'sartoria.marchetti'),
      storyRepository: StoryRepositoryFake(),
      safetyRepository: SafetyRepositoryFake(),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Agbada-inspired'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('More').last);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Report Story'), findsWidgets);
    // Far longer than an item plays.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('Report Story'), findsWidgets);
    expect(find.textContaining('Agbada-inspired'), findsOneWidget);

    await tester.tap(find.text('Spam or scam'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.widgetWithText(Button, 'Submit Report'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Block Sartoria Marchetti'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
