import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/stories/presentation/own_story_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_player.dart';
import 'package:apparule/src/features/stories/presentation/story_states.dart';
import 'package:apparule/src/features/stories/presentation/story_viewer_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

Future<void> _open(
  WidgetTester tester,
  Size size,
  String path,
  double scale,
) async {
  useWindow(tester, size, textScale: scale);
  await pumpBootedApp(
    tester,
    settle: false,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  routerOf(tester).go(path);
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  expect(tester.takeException(), isNull);
}

void main() {
  for (final size in adaptiveSizes) {
    final phone = size.size.width < 600;
    for (final scale in <double>[1, 2]) {
      group('${size.name} at ${scale}x text', () {
        testWidgets("a person's stories: a 9:16 card, no rail", (tester) async {
          await _open(tester, size.size, '/stories/sartoria.marchetti', scale);
          expect(find.byType(StoryViewerScreen), findsOneWidget);
          expect(find.byType(StoryPlayer), findsOneWidget);
          expect(find.byType(AppSideRail), findsNothing);
          final frame = find.byType(StoryCardFrame);
          if (phone) {
            expect(frame, findsNothing);
          } else {
            final rect = tester.getRect(frame);
            expect(
              rect.width / (rect.height - StoryCard.replyBlock),
              closeTo(9 / 16, 0.002),
            );
            // Inside the margins: the row of people moves so its ends meet
            // the margins (StoryCard.stripShift).
            final w = size.size.width;
            final margin = AdaptiveMetrics.pageMargin(w);
            expect(rect.left, greaterThanOrEqualTo(margin - 1));
            expect(rect.right, lessThanOrEqualTo(w - margin + 1));
            expect(rect.top, greaterThan(0));
            expect(rect.bottom, lessThanOrEqualTo(size.size.height));
          }
        });

        testWidgets('your story: the card with Seen by', (tester) async {
          await _open(tester, size.size, '/stories/own', scale);
          expect(find.byType(OwnStoryScreen), findsOneWidget);
          expect(find.byType(AppSideRail), findsNothing);
          expect(
            find.byType(StoryCardFrame),
            phone ? findsNothing : findsOneWidget,
          );
        });
      });
    }
  }
}
