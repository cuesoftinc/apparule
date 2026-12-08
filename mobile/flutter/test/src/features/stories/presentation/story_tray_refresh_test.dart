import 'dart:async';

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:apparule/src/features/stories/presentation/story_viewers_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/pump_app.dart';

/// A story posted or deleted reaches every reader of the tray in the same
/// session: Home's Your Story, the profile avatar's "a story is up" and the
/// own stories.
void main() {
  const noPhotos = Capabilities(uploadsImages: false);

  void useWindow(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// What Home and the profile read, and a way to the viewers sheet and
  /// the creator.
  Widget probe({StoryItem? item}) => Consumer(
    builder: (context, ref, _) {
      final tray = ref.watch(homeStoryTrayProvider).value;
      final own = tray?.where((e) => e.kind == StoryTrayKind.own).toList();
      final up = ref.watch(ownStoryUpProvider).value;
      return Column(
        children: <Widget>[
          Text('your story: ${own == null ? '?' : own.isNotEmpty}'),
          Text('has story: ${own?.firstOrNull?.hasStory}'),
          Text('own up: $up'),
          if (item != null)
            TextButton(
              onPressed: () =>
                  unawaited(showStoryViewersSheet(context, item: item)),
              child: const Text('viewers'),
            ),
          TextButton(
            onPressed: () => unawaited(
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const StoryCreatorScreen(),
                ),
              ),
            ),
            child: const Text('create'),
          ),
        ],
      );
    },
  );

  testWidgets(
    'deleting the last own story takes Your Story and the avatar story away '
    'where photos are off',
    (tester) async {
      useWindow(tester);
      final viewer = ViewerPersona.shopper.username;
      final repo = StoryRepositoryFake(viewer: viewer);
      final item = (await repo.group(viewer)).items.single;
      await tester.pumpApp(
        probe(item: item),
        storyRepository: repo,
        overrides: <Override>[capabilitiesAre(noPhotos)],
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('your story: true'), findsOneWidget);
      expect(find.text('own up: true'), findsOneWidget);

      await tester.tap(find.text('viewers'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Delete This Story'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('your story: false'), findsOneWidget);
      expect(find.text('own up: false'), findsOneWidget);
    },
  );

  testWidgets('posting a story marks Your Story and the avatar as up', (
    tester,
  ) async {
    useWindow(tester);
    final viewer = ViewerPersona.designer.username;
    await tester.pumpApp(
      probe(),
      storyRepository: StoryRepositoryFake(viewer: viewer),
      overrides: <Override>[capabilitiesAre(Capabilities.all)],
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('has story: false'), findsOneWidget);
    expect(find.text('own up: false'), findsOneWidget);

    await tester.tap(find.text('create'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.bySemanticsLabel('Take photo'));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.bySemanticsLabel('Post story'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(StoryCreatorScreen), findsNothing);
    expect(find.text('has story: true'), findsOneWidget);
    expect(find.text('own up: true'), findsOneWidget);
  });
}
