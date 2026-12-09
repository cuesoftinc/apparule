import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/features/models/data/models_repository_fake.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// Edit Tags on a published look: the options menu offers it to the author
/// only, and saving replaces the tags and the chips follow.
const ModelRef _ines = ModelRef(
  id: 'ines.benali',
  username: 'ines.benali',
  displayName: 'Inès Benali',
);

Post _post() => Post(
  id: 'post-edit',
  designer: const PostDesigner(
    id: 'maisonadaora',
    username: 'maisonadaora',
    displayName: 'Maison Adaora',
  ),
  caption: 'Gown',
  styleTags: const <String>[],
  media: const <PostMedia>[],
  likeCount: 0,
  commentCount: 0,
  createdAt: DateTime(2026, 12),
  currency: '',
  modelTags: const <ModelRef>[_ines],
);

const SignedInViewer _author = SignedInViewer(
  id: 'maisonadaora',
  username: 'maisonadaora',
  displayName: 'Maison Adaora',
  isDesigner: true,
  isAdult: true,
);

const SignedInViewer _other = SignedInViewer(
  id: 'temi.adeyemi',
  username: 'temi.adeyemi',
  displayName: 'Temitope Adeyemi',
  isAdult: true,
);

Future<void> _pump(
  WidgetTester tester,
  SignedInViewer viewer,
  ModelsRepositoryFake models,
) async {
  tester.view
    ..physicalSize = const Size(393, 2000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    Scaffold(
      body: SingleChildScrollView(
        child: PostFeedCard(post: _post(), ring: StoryRingKind.seen),
      ),
    ),
    reducedMotion: true,
    signedInViewer: viewer,
    modelsRepository: models,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the author sees Edit Tags in the options menu', (tester) async {
    await _pump(tester, _author, ModelsRepositoryFake());

    await tester.tap(find.bySemanticsLabel('More options'));
    await tester.pumpAndSettle();

    expect(find.text('Edit Tags'), findsOneWidget);
    expect(find.text('Report Post'), findsNothing);
  });

  testWidgets('another account does not', (tester) async {
    await _pump(tester, _other, ModelsRepositoryFake());

    await tester.tap(find.bySemanticsLabel('More options'));
    await tester.pumpAndSettle();

    expect(find.text('Edit Tags'), findsNothing);
    expect(find.text('Report Post'), findsOneWidget);
  });

  testWidgets('saving replaces the tags and the chips follow', (tester) async {
    final models = ModelsRepositoryFake(viewer: 'maisonadaora');
    await _pump(tester, _author, models);
    expect(find.text('Inès Benali'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit Tags'));
    await tester.pumpAndSettle();

    // The sheet opens with the current tag chosen.
    await tester.enterText(find.byType(TextField), 'ines');
    await tester.pumpAndSettle();
    expect(find.text('Tagged'), findsOneWidget);

    // Swap Inès for Aïcha.
    await tester.tap(find.text('Tagged'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'aicha');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add').last);
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(models.tagsOf('post-edit').map((m) => m.username), <String>[
      'aicha.kone',
    ]);
    expect(find.text('Aïcha Koné'), findsOneWidget);
    expect(find.text('Inès Benali'), findsNothing);
    expect(find.text('Tags saved'), findsOneWidget);
  });

  testWidgets('a refused save keeps the chips', (tester) async {
    final models = ModelsRepositoryFake(viewer: 'maisonadaora');
    await _pump(tester, _author, models);
    models.failNext = StateError('offline');

    await tester.tap(find.bySemanticsLabel('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit Tags'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.text('Inès Benali'), findsOneWidget);
    expect(find.text('Couldn’t save the tags. Try again.'), findsOneWidget);
  });
}
