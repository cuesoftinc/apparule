import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/feed/presentation/post_options_sheet.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// F3-2: Delete Post is the author's, and it always asks first.
void main() {
  const me = 'ada.real';

  Future<void> pumpOptions(
    WidgetTester tester, {
    required String author,
    VoidCallback? onDelete,
  }) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showPostOptionsSheet(
                context,
                postId: 'p1',
                authorUsername: author,
                authorName: author,
                onDelete: onDelete,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      safetyRepository: SafetyRepositoryFake(),
      signedInViewer: const SignedInViewer(
        id: 'acct-$me',
        username: me,
        displayName: me,
      ),
      reducedMotion: true,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('your own post offers Delete Post, and Report is left out', (
    tester,
  ) async {
    await pumpOptions(tester, author: me, onDelete: () {});
    expect(find.text('Delete Post'), findsOneWidget);
    expect(find.text('Report Post'), findsNothing);
  });

  testWidgets("someone else's post never offers Delete Post", (tester) async {
    await pumpOptions(tester, author: 'bola', onDelete: () {});
    expect(find.text('Delete Post'), findsNothing);
    expect(find.text('Report Post'), findsOneWidget);
  });

  testWidgets('a screen that cannot delete shows no Delete Post', (
    tester,
  ) async {
    await pumpOptions(tester, author: me);
    expect(find.text('Delete Post'), findsNothing);
  });

  testWidgets('Delete Post asks first and deletes only on confirm', (
    tester,
  ) async {
    var deleted = 0;
    await pumpOptions(tester, author: me, onDelete: () => deleted++);

    await tester.tap(find.text('Delete Post'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Post?'), findsOneWidget);
    expect(deleted, 0);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(deleted, 0);
    expect(find.text('Delete Post?'), findsNothing);
  });

  testWidgets('confirming Delete Post runs the delete once', (tester) async {
    var deleted = 0;
    await pumpOptions(tester, author: me, onDelete: () => deleted++);

    await tester.tap(find.text('Delete Post'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Delete Post'));
    await tester.pumpAndSettle();

    expect(deleted, 1);
    expect(find.text('Delete Post?'), findsNothing);
  });
}
