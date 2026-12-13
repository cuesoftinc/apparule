import 'package:apparule/src/core/sample/sample_posts.dart';
import 'package:apparule/src/features/feed/presentation/post_options_sheet.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/reels/presentation/reel_comments_sheet.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// A person never sees Report on their own content: the own-item checks read
/// the signed-in account (GET /me where the app talks to the API), never the
/// sample persona, which here is someone else.
void main() {
  const me = 'ada.real';

  Future<void> pumpButton(
    WidgetTester tester,
    Future<void> Function(BuildContext context) onTap, {
    Size size = const Size(393, 852),
    String viewer = me,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => onTap(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      safetyRepository: SafetyRepositoryFake(),
      signedInViewer: SignedInViewer(
        id: 'acct-$viewer',
        username: viewer,
        displayName: viewer,
      ),
      reducedMotion: true,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a long press on your own comment opens no Report Sheet', (
    tester,
  ) async {
    await pumpButton(
      tester,
      (context) => reportComment(context, id: 'c1', author: me),
    );
    expect(find.text('Report Comment'), findsNothing);
  });

  testWidgets("someone else's comment opens the Report Sheet", (tester) async {
    await pumpButton(
      tester,
      (context) => reportComment(context, id: 'c1', author: 'bola'),
    );
    expect(find.text('Report Comment'), findsWidgets);
  });

  testWidgets('your own post has no Report in its options', (tester) async {
    await pumpButton(
      tester,
      (context) => showPostOptionsSheet(
        context,
        postId: 'p1',
        authorUsername: me,
        authorName: 'Ada',
      ),
    );
    expect(find.text('Copy Link'), findsOneWidget);
    expect(find.text('Report Post'), findsNothing);
  });

  testWidgets("someone else's post has Report in its options", (tester) async {
    await pumpButton(
      tester,
      (context) => showPostOptionsSheet(
        context,
        postId: 'p1',
        authorUsername: 'bola',
        authorName: 'Bola',
      ),
    );
    expect(find.text('Report Post'), findsOneWidget);
  });

  // A Reel comment the person just sent is theirs: no Report on it, while the
  // lines of others still open the Sheet.
  testWidgets('your just-sent Reel comment opens no Report Sheet', (
    tester,
  ) async {
    // A Reel with comments by others.
    final reel = sampleReels
        .where((r) => sampleReelCommentsFor(r.id).isNotEmpty)
        .reduce(
          (a, b) =>
              sampleReelCommentsFor(a.id).length <=
                  sampleReelCommentsFor(b.id).length
              ? a
              : b,
        );
    final other = sampleReelCommentsFor(reel.id).first;
    await pumpButton(
      tester,
      (context) => showReelCommentsSheet(
        context,
        reelId: reel.id,
        now: DateTime.utc(2026, 7, 22, 12),
      ),
      // The fake set's composer comments are the §6 test user's.
      viewer: 'temi.adeyemi',
    );
    await tester.enterText(find.byType(TextField), 'my own words');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send').last);
    await tester.pumpAndSettle();
    // The new line is the list's last row: scroll the list to its end.
    final list = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('my own words', findRichText: true),
      120,
      scrollable: list,
    );
    await tester.pumpAndSettle();
    expect(find.text('my own words', findRichText: true), findsOneWidget);

    await tester.longPress(find.text('my own words', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('Report Comment'), findsNothing);

    await tester.scrollUntilVisible(
      find.text(other.text, findRichText: true),
      -120,
      scrollable: list,
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text(other.text, findRichText: true).first);
    await tester.pumpAndSettle();
    expect(find.text('Report Comment'), findsWidgets);
  });
}
