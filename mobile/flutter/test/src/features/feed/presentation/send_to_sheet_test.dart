import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/member_row.dart';
import 'package:apparule/src/core/ui/recipient_chip.dart';
import 'package:apparule/src/features/feed/presentation/post_share_actions.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/message_cards.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/no_share_sheet.dart';
import '../../../../helpers/pump_app.dart';

/// Records the cards and texts sent, and fails a send on demand.
class _Repo extends ConversationRepositoryFake {
  final List<String> cards = <String>[];
  final List<String> texts = <String>[];
  bool failCards = false;

  @override
  Future<Message> sendPost(String conversationId, String postId) async {
    if (failCards) throw StateError('send failed');
    cards.add(postId);
    return super.sendPost(conversationId, postId);
  }

  @override
  Future<Message> send(
    String conversationId,
    String text, {
    String? replyToId,
  }) {
    texts.add(text);
    return super.send(conversationId, text, replyToId: replyToId);
  }
}

Future<void> _tapSend(WidgetTester tester) async {
  final send = find.widgetWithText(Button, 'Send');
  await tester.ensureVisible(send);
  await tester.pumpAndSettle();
  await tester.tap(send);
  await tester.pumpAndSettle();
}

Finder _row(String username) =>
    find.byKey(ValueKey<String>('send-to-$username'));

Future<void> _pumpSheet(
  WidgetTester tester,
  _Repo repo, {
  Size size = const Size(402, 874),
  String author = 'maisonadaora',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    Scaffold(
      body: Consumer(
        builder: (context, ref, _) => Center(
          child: ElevatedButton(
            onPressed: () => sharePostLink(
              context,
              ref,
              _post,
              authorUsername: author,
              authorName: 'Maison Adaora',
              authorCity: 'Lagos',
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
    conversationRepository: repo,
    reducedMotion: true,
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

const String _post = 'post-iyabo-agbada-royal';

void main() {
  useNoShareSheet();
  testWidgets('the designer is pinned first and listed once', (tester) async {
    await _pumpSheet(tester, _Repo());
    expect(find.text('Send To'), findsOneWidget);
    expect(find.text('Designer'), findsOneWidget);
    expect(find.text('People You Follow'), findsOneWidget);
    expect(_row('maisonadaora'), findsOneWidget);
    expect(find.text('Designer · Lagos'), findsOneWidget);
    final pinned = tester.getTopLeft(_row('maisonadaora')).dy;
    final others = find.byType(MemberRow);
    expect(others, findsWidgets);
    for (final row in others.evaluate().skip(1)) {
      expect(
        tester.getTopLeft(find.byWidget(row.widget)).dy,
        greaterThan(pinned),
      );
    }
    expect(
      tester.getTopLeft(find.text('People You Follow')).dy,
      greaterThan(pinned),
    );
  });

  testWidgets('sending posts the card in the chat and confirms', (
    tester,
  ) async {
    final repo = _Repo();
    await _pumpSheet(tester, repo);
    await tester.tap(_row('maisonadaora'));
    await tester.pumpAndSettle();
    expect(find.byType(RecipientChip), findsOneWidget);
    await _tapSend(tester);
    await tester.pumpAndSettle();
    expect(repo.cards, <String>[_post]);
    expect(find.text('Sent to Maison Adaora'), findsOneWidget);
    expect(find.text('Send To'), findsNothing);
  });

  testWidgets('a note goes after the card', (tester) async {
    final repo = _Repo();
    await _pumpSheet(tester, repo);
    await tester.tap(_row('maisonadaora'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).last,
      'in ivory?',
    );
    await _tapSend(tester);
    await tester.pumpAndSettle();
    expect(repo.cards, <String>[_post]);
    expect(repo.texts, <String>['in ivory?']);
  });

  testWidgets('a failed send says so, keeps the person and can retry', (
    tester,
  ) async {
    final repo = _Repo()..failCards = true;
    await _pumpSheet(tester, repo);
    await tester.tap(_row('maisonadaora'));
    await tester.pumpAndSettle();
    await _tapSend(tester);
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t send. Try again.'), findsOneWidget);
    expect(find.text('Send To'), findsOneWidget);
    expect(find.byType(RecipientChip), findsOneWidget);
    repo.failCards = false;
    await _tapSend(tester);
    await tester.pumpAndSettle();
    expect(repo.cards, <String>[_post]);
    expect(find.text('Send To'), findsNothing);
  });

  testWidgets('search narrows the people and unpins the designer', (
    tester,
  ) async {
    await _pumpSheet(tester, _Repo());
    await tester.enterText(find.byType(TextField).first, 'Iyabo');
    await tester.pumpAndSettle();
    expect(_row('iyabo.asooke'), findsOneWidget);
    expect(_row('maisonadaora'), findsNothing);
    expect(find.text('Designer'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'zzzz-nobody');
    await tester.pumpAndSettle();
    expect(find.text('No accounts match'), findsOneWidget);
  });

  testWidgets('the link rows stay below for outside apps', (tester) async {
    await _pumpSheet(tester, _Repo());
    expect(find.text('Share Link'), findsOneWidget);
    expect(find.text('Share Link + My Measurements'), findsOneWidget);
    expect(find.text('Report Post'), findsOneWidget);
    await tester.tap(find.text('Share Link'));
    // The toast leaves on its own after kToastDuration: read it before then.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Send To'), findsNothing);
    expect(find.text('Link copied'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('Report Post is hidden on the viewer own post', (tester) async {
    await _pumpSheet(tester, _Repo(), author: 'temi.adeyemi');
    expect(find.text('Share Link'), findsOneWidget);
    expect(find.text('Report Post'), findsNothing);
  });

  testWidgets('under 600 wide the sheet is a bottom sheet', (tester) async {
    await _pumpSheet(tester, _Repo(), size: const Size(402, 874));
    final sheet = tester.getRect(find.byType(BottomSheet));
    expect(sheet.bottom, 874);
    expect(sheet.width, 402);
  });

  testWidgets('from 600 wide the sheet is a centred card', (tester) async {
    await _pumpSheet(tester, _Repo(), size: const Size(744, 1133));
    expect(find.byType(BottomSheet), findsNothing);
    final title = tester.getCenter(find.text('Send To'));
    expect(title.dx, closeTo(372, 1));
    final search = tester.getRect(find.byType(TextField).first);
    expect(search.width, lessThanOrEqualTo(580));
  });

  testWidgets('Message Designer attaches the look above the composer', (
    tester,
  ) async {
    final repo = _Repo();
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const ChatScreen(id: 'conv-obi'),
      conversationRepository: repo,
      reducedMotion: true,
    );
    await tester.pumpAndSettle();
    expect(find.byType(AttachedLookCard), findsNothing);
    ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    ).read(attachedLookProvider.notifier).attach('conv-obi', _post);
    await tester.pumpAndSettle();
    expect(find.byType(AttachedLookCard), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'in ivory?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(repo.cards, <String>[_post]);
    expect(repo.texts, <String>['in ivory?']);
    expect(find.byType(AttachedLookCard), findsNothing);
  });

  testWidgets('removing the attached look sends nothing', (tester) async {
    final repo = _Repo();
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const ChatScreen(id: 'conv-obi'),
      conversationRepository: repo,
      reducedMotion: true,
    );
    await tester.pumpAndSettle();
    ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    ).read(attachedLookProvider.notifier).attach('conv-obi', _post);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Remove attached look'));
    await tester.pumpAndSettle();
    expect(find.byType(AttachedLookCard), findsNothing);
    expect(repo.cards, isEmpty);
  });
}
