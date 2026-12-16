import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/garment_length_prompt.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

SignedInViewer _viewer(String username) => SignedInViewer(
  id: 'acct-$username',
  username: username,
  displayName: username,
  isDesigner: true,
  isAdult: true,
);

Post _post({bool wanted = true}) => Post(
  id: 'post-x',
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
  garmentLengthWanted: wanted,
);

void main() {
  const asked =
      'Your photo cuts off the hem. Add the garment length so its 3D '
      'garment is the right length.';

  Future<void> show(
    WidgetTester tester,
    Post post, {
    required String viewer,
    PostRepositoryFake? repository,
  }) async {
    tester.view
      ..physicalSize = const Size(393, 1200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      Scaffold(body: GarmentLengthPrompt(post: post)),
      reducedMotion: true,
      signedInViewer: _viewer(viewer),
      postRepository: repository ?? PostRepositoryFake(),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('the author is asked for the length when the hem is cut off', (
    tester,
  ) async {
    await show(tester, _post(), viewer: 'maisonadaora');
    expect(find.text(asked), findsOneWidget);
    expect(find.text('Add Garment Length'), findsOneWidget);
  });

  testWidgets('nobody else is asked, and a post that is not asking is quiet', (
    tester,
  ) async {
    await show(tester, _post(), viewer: 'someoneelse');
    expect(find.text(asked), findsNothing);
    await show(tester, _post(wanted: false), viewer: 'maisonadaora');
    expect(find.text(asked), findsNothing);
  });

  testWidgets('the sheet holds the one field, refuses a wrong length and '
      'sends a good one through the repository', (tester) async {
    final repository = PostRepositoryFake(uploadDelay: Duration.zero);
    // The fake's signed-in author is temi.adeyemi: a post made here is theirs.
    final made = await tester.runAsync(
      () => repository.createPost(
        caption: 'Gown',
        media: const <PostMedia>[
          PostMedia(url: '/social/looks/iyabo-agbada-royal.jpg', altText: 'x'),
        ],
      ),
    );
    final id = made!.id;
    await show(
      tester,
      made.copyWith(garmentLengthWanted: true),
      viewer: 'temi.adeyemi',
      repository: repository,
    );
    await tester.tap(find.text('Add Garment Length'));
    await tester.pumpAndSettle();
    expect(find.text('Garment length (cm)'), findsWidgets);

    await tester.enterText(find.byType(TextField), '12');
    await tester.pump();
    expect(find.text('Garment length must be 20 to 300 cm.'), findsOneWidget);
    expect(
      tester
          .widget<Button>(find.widgetWithText(Button, 'Save Length'))
          .onPressed,
      isNull,
    );

    await tester.enterText(find.byType(TextField), '138');
    await tester.pump();
    await tester.tap(find.text('Save Length'));
    await tester.pumpAndSettle();
    final saved = await tester.runAsync(() => repository.post(id));
    expect(saved!.garmentLengthCm, 138);
    expect(saved.garmentLengthWanted, isFalse);
    expect(find.text(asked), findsNothing);
  });
}
