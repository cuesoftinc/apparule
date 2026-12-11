import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/floating_bar_host.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/ui/photo_viewer.dart';
import 'package:apparule/src/features/feed/data/media_picker_service_fake.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// Photos and quote replies in a chat: pick, stage, send, open full screen;
/// Reply from the long-press menu and by swiping, the quote above the reply
/// and the tap on it.
const String _line =
    'Yes, I can do ivory with longer sleeves. Ready in five days.';

void main() {
  late ConversationRepositoryFake repo;

  Future<void> open(WidgetTester tester, {String id = 'conv-obi'}) async {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repo = ConversationRepositoryFake();
    await tester.pumpApp(
      reducedMotion: true,
      ChatScreen(id: id),
      conversationRepository: repo,
      mediaPickerService: MediaPickerServiceFake(),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('photos are staged, sent as one message and open full screen', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Photos'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Remove Photo'), findsNWidgets(3));

    await tester.tap(find.bySemanticsLabel('Remove Photo').first);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Remove Photo'), findsNWidgets(2));

    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Remove Photo'), findsNothing);
    expect(find.bySemanticsLabel('Open Photo'), findsNWidgets(2));

    await tester.tap(find.bySemanticsLabel('Open Photo').first);
    await tester.pumpAndSettle();
    expect(find.byType(PhotoViewer), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(PhotoViewer), findsNothing);
  });

  testWidgets('photos and the reply sit in the composer bar, on glass', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Photos'));
    await tester.pumpAndSettle();
    await tester.drag(find.text(_line), const Offset(-120, 0));
    await tester.pumpAndSettle();
    final composer = tester.getRect(find.byType(AppComposer));
    for (final strip in <Finder>[
      find.byType(AppComposerPhotos),
      find.byType(AppComposerReplyChip),
    ]) {
      expect(
        find.ancestor(of: strip, matching: find.byType(FloatingBarHost)),
        findsOneWidget,
      );
      final rect = tester.getRect(strip);
      expect(rect.bottom, lessThanOrEqualTo(composer.top));
      expect(rect.left, greaterThanOrEqualTo(composer.left));
      expect(rect.right, lessThanOrEqualTo(composer.right));
    }
    expect(find.byType(FloatingGlass), findsAtLeastNWidgets(3));
    // The last bubble clears the whole bar, strips included.
    final bar = tester.getRect(find.byType(AppComposerPhotos)).top;
    expect(
      tester.getRect(find.byType(MessageBubble).last).bottom,
      lessThanOrEqualTo(bar),
    );
  });

  testWidgets('the camera adds one photo', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Camera'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Remove Photo'), findsOneWidget);
  });

  testWidgets('Reply from the menu quotes the message above the reply', (
    tester,
  ) async {
    await open(tester);
    await tester.longPress(find.text(_line));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Replying to'), findsOneWidget);

    await tester.enterText(find.byType(EditableText), 'Perfect, thank you');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Replying to'), findsNothing);
    expect(find.text('Perfect, thank you'), findsOneWidget);
    expect(repo.sentQuoteFor('conv-obi')?.preview, _line);
    // The quote is drawn once above the reply, beside the original line.
    expect(find.text(_line), findsNWidgets(2));
    await tester.tap(find.text(_line).last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('swiping a bubble sideways starts a reply and can be cancelled', (
    tester,
  ) async {
    await open(tester);
    await tester.drag(find.text(_line), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('Replying to'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Cancel Reply'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Replying to'), findsNothing);
    expect(find.byType(MessageBubble), findsWidgets);
  });

  testWidgets('an order thread takes photos and replies like a chat', (
    tester,
  ) async {
    await open(tester, id: 'conv-order-1042');
    expect(find.bySemanticsLabel('Photos'), findsOneWidget);
    expect(find.bySemanticsLabel('Camera'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Photos'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Remove Photo'), findsNWidgets(3));
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Open Photo'), findsNWidgets(3));

    await tester.drag(find.text('Quote sent, ₦45,000'), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('Replying to'), findsOneWidget);
  });
}
