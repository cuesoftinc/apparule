import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_screen.dart';
import 'package:apparule/src/features/messaging/presentation/message_actions.dart';
import 'package:apparule/src/features/reels/presentation/reel_comments_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/notched.dart';
import '../../../helpers/pump_app.dart';

const Size _screen = Size(402, 874);

Widget _opener(Future<void> Function(BuildContext, WidgetRef) open) => Scaffold(
  body: Consumer(
    builder: (context, ref, _) => Center(
      child: ElevatedButton(
        onPressed: () => open(context, ref),
        child: const Text('Open'),
      ),
    ),
  ),
);

Future<void> _expectToBottom(
  WidgetTester tester,
  Future<void> Function(BuildContext, WidgetRef) open,
  Finder surface,
) async {
  applyNotchedView(tester, size: _screen);
  await tester.pumpApp(_opener(open));
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();

  final rect = tester.getRect(surface);
  expect(rect.bottom, _screen.height, reason: 'sheet stops short');
  expect(rect.left, 0);
  expect(rect.right, _screen.width);
  final scrim = tester.getRect(
    find.byWidgetPredicate((w) => w is ModalBarrier && w.color == kModalDim),
  );
  expect(scrim, Offset.zero & _screen, reason: 'scrim stops short');
}

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    testWidgets('share sheet reaches the bottom edge on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _expectToBottom(
        tester,
        (context, ref) => sharePostLink(context, ref, 'p1'),
        find.byType(BottomSheet),
      );
    });

    testWidgets('reel comments sheet reaches the bottom edge on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _expectToBottom(
        tester,
        (context, ref) => showReelCommentsSheet(
          context,
          reelId: 'r1',
          now: DateTime(2026, 12, 5),
        ),
        find.descendant(
          of: find.byType(ReelCommentsSheet),
          matching: find.byType(ClipRRect),
        ),
      );
    });

    testWidgets('actions sheet reaches the bottom edge on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _expectToBottom(
        tester,
        (context, ref) => showMessageActions<int>(
          context,
          title: 'More',
          actions: const <MessageActionItem<int>>[],
        ),
        find.byType(BottomSheet),
      );
    });
  }
}
