import 'package:apparule/src/core/ui/chat_composer.dart';
import 'package:apparule/src/core/ui/chat_thread_view.dart';
import 'package:apparule/src/core/ui/conversation_row.dart';
import 'package:apparule/src/core/ui/date_divider.dart';
import 'package:apparule/src/core/ui/member_row.dart';
import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/ui/order_card.dart';
import 'package:apparule/src/core/ui/recipient_chip.dart';
import 'package:apparule/src/core/ui/request_banner.dart';
import 'package:apparule/src/core/ui/shared_look_card.dart';
import 'package:apparule/src/core/ui/snapshot_row.dart';
import 'package:apparule/src/core/ui/timeline_connector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      group('messaging parts (${brightness.name} ${platform.name})', () {
        Future<void> pump(WidgetTester tester, Widget child) => pumpComponent(
          tester,
          child,
          brightness: brightness,
          platform: platform,
          size: const Size(430, 900),
          alignment: Alignment.topCenter,
        );

        testWidgets('ConversationRow kinds, unread and taps', (tester) async {
          var taps = 0;
          for (final kind in ConversationKind.values) {
            for (final unread in <bool>[false, true]) {
              await pump(
                tester,
                SizedBox(
                  width: 393,
                  child: ConversationRow(
                    kind: kind,
                    name: 'Obiageli Nnamdi',
                    preview: 'Can you do it in ivory?',
                    time: '2m',
                    unread: unread,
                    onPressed: () => taps++,
                  ),
                ),
              );
              expect(tester.getSize(find.byType(ConversationRow)).height, 72);
              expect(
                find.text('Order'),
                kind == ConversationKind.order ? findsOneWidget : findsNothing,
              );
              await tester.tap(find.byType(ConversationRow));
            }
          }
          expect(taps, 8);
        });

        testWidgets('MessageBubble kinds and delivery states', (tester) async {
          for (final delivery in MessageDelivery.values) {
            await pump(
              tester,
              SizedBox(
                width: 393,
                child: MessageBubble(
                  side: MessageSide.sent,
                  kind: MessageKind.text,
                  text: 'Yes, I can do ivory.',
                  delivery: delivery,
                  onRetry: () {},
                ),
              ),
            );
            expect(find.text('Yes, I can do ivory.'), findsOneWidget);
            expect(
              find.text(
                const <MessageDelivery, String>{
                  MessageDelivery.sending: 'Sending…',
                  MessageDelivery.sent: 'Sent',
                  MessageDelivery.failed: 'Not sent. Tap to retry',
                  MessageDelivery.read: 'Sent',
                }[delivery]!,
              ),
              delivery == MessageDelivery.sending
                  ? findsNothing
                  : findsOneWidget,
            );
          }
          await pump(
            tester,
            const SizedBox(
              width: 393,
              child: MessageBubble(
                side: MessageSide.received,
                kind: MessageKind.storyReply,
                text: 'Love the colour!',
                showAvatar: true,
                avatarName: 'Obiageli Nnamdi',
              ),
            ),
          );
          expect(find.text('Replied to a story'), findsOneWidget);
          await pump(
            tester,
            const SizedBox(
              width: 393,
              child: MessageBubble(
                side: MessageSide.received,
                kind: MessageKind.system,
                text: 'You accepted this request',
              ),
            ),
          );
          expect(find.text('You accepted this request'), findsOneWidget);
        });

        testWidgets('failed bubble offers Retry', (tester) async {
          var retried = 0;
          await pump(
            tester,
            SizedBox(
              width: 393,
              child: MessageBubble(
                side: MessageSide.sent,
                kind: MessageKind.text,
                text: 'Hello',
                delivery: MessageDelivery.failed,
                onRetry: () => retried++,
              ),
            ),
          );
          await tester.tap(find.text('Not sent. Tap to retry'));
          expect(retried, 1);
        });

        testWidgets('card bubbles carry the order and look cards', (
          tester,
        ) async {
          var opened = 0;
          await pump(
            tester,
            SizedBox(
              width: 393,
              child: MessageBubble(
                side: MessageSide.sent,
                kind: MessageKind.orderCard,
                card: MessageCardBody(
                  title: 'Agbada and Gele Set',
                  subtitle: 'Order APR-1042 · ₦98,000',
                  image: null,
                  badge: 'Quote Sent',
                  actionLabel: 'View Order',
                  onAction: () => opened++,
                ),
              ),
            ),
          );
          await tester.tap(find.text('View Order'));
          expect(opened, 1);
          await pump(
            tester,
            SizedBox(
              width: 393,
              child: SharedLookCard(
                title: 'Ankara Suit',
                price: '₦142,000',
                authorName: 'Sartoria Marchetti',
                image: null,
                fitLabel: 'Fits You',
                onOpen: () => opened++,
              ),
            ),
          );
          final card = tester.getSize(
            find.descendant(
              of: find.byType(SharedLookCard),
              matching: find.byType(ClipRRect),
            ),
          );
          expect(card, const Size(180, 320));
          expect(find.text('Sartoria Marchetti'), findsOneWidget);
          expect(find.text('Fits You'), findsOneWidget);
          await tester.tap(find.text('Ankara Suit'));
          expect(opened, 2);
        });

        testWidgets('ChatComposer sends typed text and swaps to Send', (
          tester,
        ) async {
          final sent = <String>[];
          final controller = TextEditingController();
          addTearDown(controller.dispose);
          await pump(
            tester,
            SizedBox(
              width: 393,
              child: ChatComposer(
                controller: controller,
                onSend: sent.add,
                onCamera: () {},
              ),
            ),
          );
          expect(find.bySemanticsLabel('Send'), findsNothing);
          await tester.enterText(find.byType(TextField), 'Hi there');
          await tester.pump();
          await tester.tap(find.bySemanticsLabel('Send'));
          expect(sent, <String>['Hi there']);
          await pump(
            tester,
            SizedBox(
              width: 393,
              child: ChatComposer(
                controller: controller,
                onSend: sent.add,
                onCamera: () {},
                state: ChatComposerState.disabled,
              ),
            ),
          );
          expect(
            tester.widget<TextField>(find.byType(TextField)).enabled,
            isFalse,
          );
        });

        testWidgets('ChatThreadView dates, avatar runs, typing, composer', (
          tester,
        ) async {
          final now = DateTime(2026, 12, 5, 9, 41);
          final controller = TextEditingController();
          addTearDown(controller.dispose);
          final retried = <String>[];
          await pump(
            tester,
            SizedBox(
              width: 393,
              height: 800,
              child: ChatThreadView(
                now: now,
                controller: controller,
                onSend: (_) {},
                onCamera: () {},
                onRetry: retried.add,
                typing: true,
                items: <ChatThreadItem>[
                  ChatThreadItem(
                    id: 'a',
                    side: MessageSide.received,
                    kind: MessageKind.text,
                    at: DateTime(2026, 12, 4, 20),
                    text: 'Can you make it in ivory?',
                    authorName: 'Obiageli Nnamdi',
                  ),
                  ChatThreadItem(
                    id: 'b',
                    side: MessageSide.sent,
                    kind: MessageKind.text,
                    at: DateTime(2026, 12, 5, 8),
                    text: 'Yes, ready in five days.',
                    delivery: MessageDelivery.failed,
                  ),
                ],
              ),
            ),
          );
          expect(find.text('Yesterday'), findsOneWidget);
          expect(find.text('Today'), findsOneWidget);
          expect(find.bySemanticsLabel('Responding'), findsOneWidget);
          await tester.tap(find.text('Not sent. Tap to retry'));
          expect(retried, <String>['b']);
        });

        testWidgets('DateDivider, RequestBanner, MemberRow, RecipientChip', (
          tester,
        ) async {
          final taps = <String>[];
          await pump(
            tester,
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SizedBox(width: 393, child: DateDivider(label: 'Today')),
                SizedBox(
                  width: 393,
                  child: RequestBanner(
                    title: 'Akosua Boateng',
                    onAccept: () => taps.add('accept'),
                    onDecline: () => taps.add('decline'),
                  ),
                ),
                SizedBox(
                  width: 393,
                  child: MemberRow(
                    name: 'Chinedu Okeke',
                    handle: '@chidi.o',
                    image: null,
                    trailing: MemberTrailing.check,
                    selected: true,
                    onPressed: () => taps.add('member'),
                  ),
                ),
                RecipientChip(
                  name: 'Lerato Dlamini',
                  image: null,
                  onRemove: () => taps.add('remove'),
                ),
              ],
            ),
          );
          await tester.tap(find.text('Accept'));
          await tester.tap(find.text('Decline'));
          await tester.tap(find.text('Chinedu Okeke'));
          await tester.tap(find.text('Lerato Dlamini'));
          expect(taps, <String>['accept', 'decline', 'member', 'remove']);
          expect(
            find.text('Declining mutes this person for 30 days.'),
            findsOneWidget,
          );
        });

        testWidgets('OrderCard all ten statuses', (tester) async {
          var taps = 0;
          for (final status in OrderCardStatus.values) {
            await pump(
              tester,
              SizedBox(
                width: 393,
                child: OrderCard(
                  title: 'Ankara Maxi Skirt Set',
                  subtitle: 'Designer · maisonadaora',
                  price: '₦40,000',
                  statusLabel: status.name,
                  status: status,
                  image: null,
                  onPressed: () => taps++,
                ),
              ),
            );
            expect(find.text('₦40,000'), findsOneWidget);
            await tester.tap(find.byType(OrderCard));
          }
          expect(taps, 10);
        });

        testWidgets('TimelineStep and SnapshotRow', (tester) async {
          var taps = 0;
          await pump(
            tester,
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SizedBox(
                  width: 393,
                  child: TimelineStep(
                    label: 'Requested',
                    caption: 'Dec 1, 12:47',
                    state: TimelineDotState.current,
                  ),
                ),
                const SizedBox(
                  width: 393,
                  child: TimelineStep(
                    label: 'Quoted',
                    caption: 'Pending',
                    state: TimelineDotState.upcoming,
                    last: true,
                  ),
                ),
                SizedBox(
                  width: 393,
                  child: SnapshotRow(
                    title: 'Snapshot, 1 Dec',
                    subtitle: 'Scan, fresh',
                    figure: '92 cm',
                    selected: true,
                    onPressed: () => taps++,
                  ),
                ),
              ],
            ),
          );
          await tester.tap(find.text('Snapshot, 1 Dec'));
          expect(taps, 1);
          expect(find.text('Dec 1, 12:47'), findsOneWidget);
        });
      });
    }
  }
}
