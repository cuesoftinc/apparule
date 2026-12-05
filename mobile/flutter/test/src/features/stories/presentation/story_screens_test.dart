import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/presentation/own_story_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_viewer_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  String states = '',
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    screen,
    overrides: [
      storyRepositoryProvider.overrideWithValue(
        StoryRepositoryFake(states: states),
      ),
    ],
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('the viewer plays an item, then a tap moves to the next', (
    tester,
  ) async {
    await _pump(
      tester,
      const StoryViewerScreen(username: 'sartoria.marchetti'),
    );
    expect(find.text('Sartoria Marchetti'), findsOneWidget);
    expect(find.textContaining('Agbada-inspired'), findsOneWidget);
    expect(find.bySemanticsLabel('Send message'), findsWidgets);

    await tester.tapAt(const Offset(300, 300));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Pearl-grey tuxedo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('your story shows Seen by and opens the viewers sheet', (
    tester,
  ) async {
    await _pump(tester, const OwnStoryScreen());
    expect(find.text('Seen by 3'), findsOneWidget);
    await tester.tap(find.text('Seen by 3'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Viewers'), findsOneWidget);
    expect(find.text('Delete This Story'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('viewer Loading, Error and No Access', (tester) async {
    await _pump(
      tester,
      const StoryViewerScreen(username: 'sartoria.marchetti'),
      states: 'loading',
    );
    expect(find.byType(Skeleton), findsWidgets);
    await tester.pumpWidget(const SizedBox());

    await _pump(
      tester,
      const StoryViewerScreen(username: 'sartoria.marchetti'),
      states: 'error',
    );
    expect(find.text("Couldn't load this story"), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await _pump(
      tester,
      const StoryViewerScreen(username: 'sartoria.marchetti'),
      states: 'noaccess',
    );
    expect(find.text("This story isn't available"), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the viewers sheet states', (tester) async {
    for (final (states, text) in <(String, String)>[
      ('viewers-empty', 'No viewers yet'),
      ('viewers-error', "Couldn't load viewers"),
    ]) {
      await _pump(tester, const OwnStoryScreen(), states: states);
      await tester.tap(find.bySemanticsLabel(RegExp('Seen by')).first);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(text), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the creator takes a photo, edits and follows the posting', (
    tester,
  ) async {
    await _pump(
      tester,
      const StoryCreatorScreen(),
      states: 'post-uploading',
    );
    expect(
      find.text('Tap for photo, hold for video · up to 15 s'),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel('Post story'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Followers'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Post story'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Posting'), findsOneWidget);
    expect(find.text('Uploading · 42%'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
