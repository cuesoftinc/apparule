import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/front_photo_prompt.dart';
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
  caption: 'Black crepe column gown',
  styleTags: const <String>[],
  media: const <PostMedia>[],
  likeCount: 0,
  commentCount: 0,
  createdAt: DateTime(2026, 12),
  currency: '',
  frontPhotoWanted: wanted,
);

void main() {
  const asked =
      'Your photos show only the back of the garment, so Try On is off. '
      'Post it again with a photo of the front.';

  Future<void> show(
    WidgetTester tester,
    Post post, {
    required String viewer,
  }) async {
    await tester.pumpApp(
      Scaffold(body: FrontPhotoPrompt(post: post)),
      reducedMotion: true,
      signedInViewer: _viewer(viewer),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('the author is asked for a front photo of a back-only post', (
    tester,
  ) async {
    await show(tester, _post(), viewer: 'maisonadaora');
    expect(find.text(asked), findsOneWidget);
  });

  testWidgets('nobody else is asked, and a post that is not asking is quiet', (
    tester,
  ) async {
    await show(tester, _post(), viewer: 'someoneelse');
    expect(find.text(asked), findsNothing);
    await show(tester, _post(wanted: false), viewer: 'maisonadaora');
    expect(find.text(asked), findsNothing);
  });
}
