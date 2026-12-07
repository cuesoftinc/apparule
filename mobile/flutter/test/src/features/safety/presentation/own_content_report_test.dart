import 'package:apparule/src/core/data/signed_in_username.dart';
import 'package:apparule/src/features/feed/presentation/post_options_sheet.dart';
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
    Future<void> Function(BuildContext context) onTap,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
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
      overrides: [signedInUsernameProvider.overrideWith((ref) async => me)],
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
}
