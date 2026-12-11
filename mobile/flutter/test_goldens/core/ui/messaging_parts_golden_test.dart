import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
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
import 'package:apparule/src/core/ui/typing_bubble.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/platform_golden.dart';

/// Conversation Row (278:2451), Message Bubble (278:2027), Chat Composer
/// (278:2065), Date Divider, Request Banner, Shared Look Card, Member Row,
/// Recipient Chip, Chat Thread View, Order Card (531:4219), Timeline Step,
/// Snapshot Row. Light and Dark, iOS and Android.
void main() {
  platformGoldenTest(
    'Conversation Row kinds',
    fileName: 'conversation_row',
    scenarios: <String, Widget Function()>{
      for (final kind in ConversationKind.values)
        for (final unread in <bool>[false, true])
          '${kind.name}${unread ? ' unread' : ''}': () => ConversationRow(
            kind: kind,
            name: 'Obiageli Nnamdi',
            preview: 'Can you do it in ivory?',
            time: '2m',
            unread: unread,
            onPressed: () {},
          ),
    },
  );

  platformGoldenTest(
    'Message Bubble kinds and states',
    fileName: 'message_bubble',
    scenarios: <String, Widget Function()>{
      for (final delivery in MessageDelivery.values)
        'sent ${delivery.name}': () => MessageBubble(
          side: MessageSide.sent,
          kind: MessageKind.text,
          text: 'Yes, I can do ivory with longer sleeves.',
          delivery: delivery,
          onRetry: () {},
        ),
      'received': () => const MessageBubble(
        side: MessageSide.received,
        kind: MessageKind.text,
        text: 'Can you make it in ivory?',
        showAvatar: true,
        avatarName: 'Obiageli Nnamdi',
      ),
      'story reply': () => const MessageBubble(
        side: MessageSide.received,
        kind: MessageKind.storyReply,
        text: 'Love the colour!',
        showAvatar: true,
        avatarName: 'Obiageli Nnamdi',
      ),
      'order card': () => MessageBubble(
        side: MessageSide.sent,
        kind: MessageKind.orderCard,
        card: MessageCardBody(
          title: 'Agbada and Gele Set',
          subtitle: 'Order APR-1042 · ₦98,000',
          image: null,
          badge: 'Quote Sent',
          actionLabel: 'View Order',
          onAction: () {},
        ),
      ),
      'shared look': () => MessageBubble(
        side: MessageSide.sent,
        kind: MessageKind.sharedLook,
        card: SharedLookCard(
          title: 'Ankara Suit',
          price: '₦142,000',
          authorName: 'Sartoria Marchetti',
          fitLabel: 'Fits You',
          image: null,
          onOpen: () {},
        ),
      ),
      'deleted': () => const MessageBubble(
        side: MessageSide.sent,
        kind: MessageKind.deleted,
        text: 'You deleted this message',
      ),
      'system': () => const MessageBubble(
        side: MessageSide.received,
        kind: MessageKind.system,
        text: 'You accepted this request',
      ),
      'typing': () => const Padding(
        padding: EdgeInsets.only(left: 48),
        child: Align(alignment: Alignment.centerLeft, child: TypingBubble()),
      ),
    },
    pumpBeforeTest: pumpFrame,
  );

  platformGoldenTest(
    'Chat Composer, banner and rows',
    fileName: 'chat_chrome',
    scenarios: <String, Widget Function()>{
      for (final state in AppComposerState.values)
        if (state != AppComposerState.sent)
          'composer ${state.name}': () => AppComposer(
            controller: TextEditingController(
              text:
                  state == AppComposerState.typing ||
                      state == AppComposerState.sending
                  ? 'Hello there'
                  : '',
            ),
            state: state,
            hint: 'Message',
            disabledHint: 'You can’t message this account',
            onSend: (_) {},
            leading: <Widget>[
              AppComposerAction(
                icon: AppIcons.camera,
                label: 'Camera',
                onPressed: () {},
              ),
            ],
          ),
      'date divider': () => const DateDivider(label: 'Today'),
      'request banner': () => RequestBanner(
        title: 'Akosua Boateng wants to message you',
        onAccept: () {},
        onDecline: () {},
      ),
      'member row': () => Column(
        children: <Widget>[
          MemberRow(
            name: 'Chinedu Okeke',
            handle: '@chidi.o',
            image: null,
            trailing: MemberTrailing.check,
            selected: true,
            onPressed: () {},
          ),
          MemberRow(
            name: 'Lerato Dlamini',
            handle: '@femi',
            image: null,
            trailing: MemberTrailing.remove,
            onPressed: () {},
          ),
        ],
      ),
      'recipient chip': () => Wrap(
        spacing: 8,
        children: <Widget>[
          RecipientChip(name: 'Lerato Dlamini', image: null, onRemove: () {}),
          RecipientChip(name: 'Chinedu Okeke', image: null, onRemove: () {}),
        ],
      ),
    },
    pumpBeforeTest: pumpFrame,
  );

  platformGoldenTest(
    'Chat Thread View',
    fileName: 'chat_thread_view',
    scenarios: <String, Widget Function()>{
      'thread': () => SizedBox(
        height: 520,
        child: ChatThreadView(
          now: DateTime(2026, 12, 5, 9, 41),
          controller: TextEditingController(),
          onSend: (_) {},
          onCamera: () {},
          typing: true,
          items: <ChatThreadItem>[
            ChatThreadItem(
              id: 'a',
              side: MessageSide.received,
              kind: MessageKind.text,
              at: DateTime(2026, 12, 5, 8),
              text: 'Can you make it in ivory, with slightly longer sleeves?',
              authorName: 'Obiageli Nnamdi',
            ),
            ChatThreadItem(
              id: 'b',
              side: MessageSide.sent,
              kind: MessageKind.text,
              at: DateTime(2026, 12, 5, 8, 5),
              text: 'Yes, I can do ivory with longer sleeves.',
            ),
          ],
        ),
      ),
    },
    pumpBeforeTest: pumpFrame,
  );

  platformGoldenTest(
    'Order Card, Timeline Step and Snapshot Row',
    fileName: 'order_parts',
    scenarios: <String, Widget Function()>{
      for (final status in OrderCardStatus.values)
        'order ${status.name}': () => OrderCard(
          title: 'Ankara Maxi Skirt Set',
          subtitle: 'Designer · maisonadaora',
          price: '₦40,000',
          statusLabel: status.name,
          status: status,
          image: null,
          onPressed: () {},
        ),
      'timeline': () => const Column(
        children: <Widget>[
          TimelineStep(
            label: 'Requested',
            caption: 'Dec 1, 12:47',
            state: TimelineDotState.done,
          ),
          TimelineStep(
            label: 'Quoted',
            caption: 'Dec 2, 09:10',
            state: TimelineDotState.current,
          ),
          TimelineStep(
            label: 'Paid',
            caption: 'Pending',
            state: TimelineDotState.upcoming,
            last: true,
          ),
        ],
      ),
      'snapshot': () => Column(
        children: <Widget>[
          SnapshotRow(
            title: 'Snapshot, 1 Dec',
            subtitle: 'Scan, fresh',
            figure: '92 cm',
            selected: true,
            onPressed: () {},
          ),
          const SizedBox(height: 8),
          SnapshotRow(
            title: 'Snapshot, 3 Oct',
            subtitle: 'Manual',
            figure: '90 cm',
            selected: false,
            onPressed: () {},
          ),
        ],
      ),
    },
    pumpBeforeTest: pumpFrame,
  );
}
