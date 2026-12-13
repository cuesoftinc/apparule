import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/theme/tokens/type_tokens.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/conversation_row.dart' as ui;
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/recipient_chip.dart';
import 'package:apparule/src/core/ui/request_banner.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/messaging/presentation/new_message_screen.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';
import '../../../../helpers/screen_variants.dart';

final double _bodyLine =
    AppTypeTokens.bodyLg.fontSize! * AppTypeTokens.bodyLg.height!;
final double _microLine =
    AppTypeTokens.micro.fontSize! * AppTypeTokens.micro.height!;
final double _captionLine =
    AppTypeTokens.caption.fontSize! * AppTypeTokens.caption.height!;

/// A fake whose reads can be held, emptied or failed per test.
class _Repo extends ConversationRepositoryFake {
  Completer<void>? hold;
  bool failInbox = false;
  bool emptyInbox = false;
  bool emptyRequests = false;
  bool failPeople = false;
  bool canSend = true;
  bool gone = false;
  bool requestSent = false;
  bool emptyThread = false;
  int failThreadAfter = -1;
  int _threadReads = 0;
  Error? sendError;

  @override
  Future<PagedPage<ConversationSummary>> inboxPage({String? cursor}) async {
    await hold?.future;
    if (failInbox) throw StateError('inbox');
    return emptyInbox
        ? const PagedPage<ConversationSummary>(<ConversationSummary>[])
        : super.inboxPage(cursor: cursor);
  }

  @override
  Future<Message> send(
    String conversationId,
    String text, {
    String? replyToId,
  }) async {
    final error = sendError;
    if (error != null) throw error;
    return super.send(conversationId, text, replyToId: replyToId);
  }

  @override
  Future<PagedPage<ConversationSummary>> requestsPage({String? cursor}) async =>
      emptyRequests
      ? const PagedPage<ConversationSummary>(<ConversationSummary>[])
      : super.requestsPage(cursor: cursor);

  @override
  Future<PagedPage<Message>> messagesPage(
    String conversationId, {
    String? cursor,
  }) async => emptyThread
      ? const PagedPage<Message>(<Message>[])
      : super.messagesPage(conversationId, cursor: cursor);

  @override
  Future<List<MessagePerson>> people(String query) async {
    await hold?.future;
    if (failPeople) throw StateError('people');
    return super.people(query);
  }

  @override
  Future<ConversationThread> thread(String id) async {
    await hold?.future;
    if (gone) throw NoAccessError('gone');
    if (failThreadAfter >= 0 && _threadReads++ >= failThreadAfter) {
      throw StateError('thread');
    }
    final t = await super.thread(id);
    return ConversationThread(
      summary: t.summary,
      members: t.members,
      memberAvatars: t.memberAvatars,
      memberNames: t.memberNames,
      memberCities: t.memberCities,
      canSend: canSend,
      requestSent: requestSent,
    );
  }
}

void main() {
  setUpAll(() async {
    const faces = <String, List<String>>{
      'Space Grotesk': <String>[
        'assets/fonts/SpaceGrotesk-Medium.ttf',
        'assets/fonts/SpaceGrotesk-Bold.ttf',
      ],
      'Plus Jakarta Sans': <String>[
        'assets/fonts/PlusJakartaSans-Regular.ttf',
        'assets/fonts/PlusJakartaSans-SemiBold.ttf',
        'assets/fonts/PlusJakartaSans-Bold.ttf',
      ],
    };
    for (final MapEntry(:key, :value) in faces.entries) {
      final loader = FontLoader(key);
      for (final asset in value) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }
  });

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    required _Repo repo,
    required ScreenVariant variant,
    bool settle = true,
    SafetyRepository? safety,
  }) async {
    final ios = variant.platform == TargetPlatform.iOS;
    tester.view
      ..physicalSize = ios ? const Size(393, 852) : const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpApp(
      reducedMotion: true,
      onPlatform(variant.platform, screen),
      conversationRepository: repo,
      safetyRepository: safety,
      themeMode: variant.mode,
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
  }

  for (final variant in screenVariants) {
    final ios = variant.platform == TargetPlatform.iOS;
    // The Figma frames start under the status bar (54 on iOS, 24 on
    // Android); the test has none, so every y is the frame y minus it.
    group('Messages (${variant.name})', () {
      testWidgets('inbox follows the Figma Inbox frame', (tester) async {
        await pump(
          tester,
          const MessagesScreen(),
          repo: _Repo(),
          variant: variant,
        );
        final header = tester.getRect(find.byType(AppHeader));
        // The inline header is the 56 top bar; Android adds its 2 px sides.
        expect(
          header.height,
          AppLayoutTokens.topBarHeight + (ios ? 0 : 2 * AppSpaceTokens.s2),
        );
        final search = tester.getRect(find.byType(SearchField));
        expect(search.left, AppLayoutTokens.pageMargin);
        expect(search.top, header.bottom + AppLayoutTokens.itemGap);
        expect(search.height, AppLayoutTokens.controlHeight);
        final segments = tester.getRect(
          find.byType(AppSegmentedControl<MessagesFolder>),
        );
        expect(segments.left, AppLayoutTokens.pageMargin);
        expect(segments.top, search.bottom + AppLayoutTokens.itemGap);
        expect(segments.height, 44);
        // The control hugs its labels: iOS a 14 pill pad and 4 between
        // segments each side, Android 16 each side, a tick and its 8 gap on
        // the selected one and a 1 px divider between; the 1 px border is
        // drawn over the bar and adds no width.
        final labelWidths = <double>[
          for (final label
              in find
                  .descendant(
                    of: find.byType(AppSegmentedControl<MessagesFolder>),
                    matching: find.byType(Text),
                  )
                  .evaluate())
            tester.getSize(find.byWidget(label.widget)).width,
        ];
        final hug = ios
            ? 2 * (AppSpaceTokens.s14 + AppSpaceTokens.s4)
            : 2 * AppSpaceTokens.s16;
        final extras = ios
            ? 0
            : 18 + AppSpaceTokens.s8 + (labelWidths.length - 1);
        expect(
          segments.width,
          closeTo(
            labelWidths.fold<double>(0, (sum, w) => sum + w + hug) + extras,
            1,
          ),
        );
        final rows = find.byType(ui.ConversationRow);
        expect(rows, findsNWidgets(7));
        final first = tester.getRect(rows.first);
        expect(first.top, segments.bottom + AppLayoutTokens.itemGap);
        expect(first.height, 80);
        expect(tester.getRect(rows.at(1)).top, first.bottom);
        expect(find.text('Obiageli Nnamdi'), findsOneWidget);
        expect(find.text('Chinedu: I can bring the fabric'), findsOneWidget);
        expect(find.text('In progress · ₦45,000'), findsOneWidget);
        expect(find.text('Order'), findsNWidgets(3));
      });

      testWidgets('requests lists the payments banner and the request row', (
        tester,
      ) async {
        await pump(
          tester,
          const MessagesScreen(),
          repo: _Repo(),
          variant: variant,
        );
        await tester.tap(find.text('Requests'));
        await tester.pumpAndSettle();
        expect(find.text('Keep payments in Apparule'), findsOneWidget);
        expect(find.byType(ui.ConversationRow), findsOneWidget);
        expect(find.text('Request'), findsOneWidget);
        expect(find.text('Hello, do you cut for tall frames?'), findsOneWidget);
      });

      testWidgets('inbox Loading, Empty and Error states', (tester) async {
        final hold = Completer<void>();
        await pump(
          tester,
          const MessagesScreen(),
          repo: _Repo()..hold = hold,
          variant: variant,
          settle: false,
        );
        expect(find.byType(ui.ConversationRow), findsNothing);
        hold.complete();
        await pump(
          tester,
          const MessagesScreen(),
          repo: _Repo()..emptyInbox = true,
          variant: variant,
        );
        expect(find.text('No messages yet'), findsOneWidget);
        expect(find.text('New Message'), findsOneWidget);
        await pump(
          tester,
          const MessagesScreen(),
          repo: _Repo()..failInbox = true,
          variant: variant,
        );
        expect(find.text('Couldn’t load your inbox'), findsOneWidget);
        expect(find.text('Try Again'), findsOneWidget);
        await pump(
          tester,
          const MessagesScreen(),
          repo: _Repo()..emptyRequests = true,
          variant: variant,
        );
        await tester.tap(find.text('Requests'));
        await tester.pumpAndSettle();
        expect(find.text('No requests'), findsOneWidget);
        expect(find.text('Keep payments in Apparule'), findsNothing);
      });

      testWidgets('a 429 on a message says to slow down', (tester) async {
        await pump(
          tester,
          const ChatScreen(id: 'conv-obi'),
          repo: _Repo()..sendError = RateLimitedError('too many'),
          variant: variant,
        );
        await tester.enterText(find.byType(TextField), 'ok');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'You’re sending messages too fast. Wait a moment and try again.',
          ),
          findsOneWidget,
        );
      });

      testWidgets('chat follows the Figma Chat frame', (tester) async {
        await pump(
          tester,
          const ChatScreen(id: 'conv-obi'),
          repo: _Repo(),
          variant: variant,
        );
        final header = tester.getRect(find.byType(AppHeader));
        expect(header.height, 56);
        final bubbles = find.byType(MessageBubble);
        // Figma: the first bubble 60 under the content top (a 56 px date
        // wrap), then 12 where the sender changes, none inside a run. Each is
        // its text lines in Body in
        // a 10 px padded bubble in a 2 px padded row, a sent one with its 4
        // px and Caption delivery line; the story reply is received, with
        // its Caption line, 86 px thumb and two 6 px gaps over the text.
        double bubble(int lines, {bool sent = false, bool story = false}) =>
            2 * AppSpaceTokens.s2 +
            (story ? _microLine + 2 * AppSpaceTokens.s6 + 86 : 0) +
            lines * _bodyLine +
            2 * AppSpaceTokens.s10 +
            (sent ? _captionLine : 0);
        final first = tester.getRect(bubbles.at(0));
        expect(first.top, header.bottom + 64);
        expect(first.height, closeTo(bubble(1, sent: true), 0.01));
        final second = tester.getRect(bubbles.at(1));
        expect(
          second.top,
          closeTo(first.bottom + AppLayoutTokens.itemGap, 0.01),
        );
        expect(second.height, closeTo(bubble(2, sent: true), 0.01));
        final story = tester.getRect(bubbles.at(2));
        expect(
          story.top,
          closeTo(second.bottom + AppLayoutTokens.itemGap, 0.01),
        );
        expect(story.height, closeTo(bubble(1, story: true), 0.01));
        // The sent bubble hugs the right edge, the received the left.
        // The floating composer is one pill, a touch target and a line tall.
        expect(
          tester.getRect(find.byType(AppComposer)).height,
          AppLayoutTokens.composerHeight,
        );
        expect(find.text('Active now'), findsOneWidget);
        expect(find.text('Sent'), findsOneWidget);
      });

      testWidgets('chat Loading, Empty, Error and No Access', (tester) async {
        final hold = Completer<void>();
        await pump(
          tester,
          const ChatScreen(id: 'conv-obi'),
          repo: _Repo()..hold = hold,
          variant: variant,
          settle: false,
        );
        expect(find.byType(MessageBubble), findsNothing);
        hold.complete();
        await pump(
          tester,
          const ChatScreen(id: 'conv-obi'),
          repo: _Repo()..emptyThread = true,
          variant: variant,
        );
        expect(find.text('Say hello'), findsOneWidget);
        expect(find.text('View Profile'), findsOneWidget);
        expect(
          find.text('Send a message to start the conversation.'),
          findsOne,
        );
        final repo = _Repo()..failThreadAfter = 1;
        await pump(
          tester,
          const ChatScreen(id: 'conv-obi'),
          repo: repo,
          variant: variant,
        );
        // Coming back to the app reads the thread again; this read fails.
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(find.text('Couldn’t load new messages'), findsOneWidget);
        expect(find.text('Showing the messages we saved.'), findsOneWidget);
        await pump(
          tester,
          const ChatScreen(id: 'conv-atelier-fans'),
          repo: _Repo()..canSend = false,
          variant: variant,
        );
        expect(find.text('You’re no longer in this group'), findsOneWidget);
        expect(find.text('4 members'), findsOneWidget);
        // Chat · No Access: a line in the thread says why.
        expect(find.text('You were removed from this group'), findsOneWidget);
      });

      testWidgets('a restricted account sees Messaging Restricted and can ask '
          'for a review', (tester) async {
        final safety = SafetyRepositoryFake(
          restriction: MessagingRestriction(until: DateTime(2026, 12, 12)),
        );
        await pump(
          tester,
          const ChatScreen(id: 'conv-obi'),
          repo: _Repo(),
          variant: variant,
          safety: safety,
        );
        expect(find.text('Messaging is restricted'), findsNWidgets(2));
        expect(
          find.text(
            'You cannot send messages until 12 Dec after reports from other '
            'members. You can still read your chats.',
          ),
          findsOneWidget,
        );
        final composer = tester.widget<AppComposer>(find.byType(AppComposer));
        expect(composer.state, AppComposerState.disabled);
        await tester.tap(find.text('Ask for Review'));
        await tester.pumpAndSettle();
        expect(safety.reviewRequests, 1);
        // Asked once: the button is off.
        expect(
          tester
              .widget<Button>(find.widgetWithText(Button, 'Ask for Review'))
              .onPressed,
          isNull,
        );
      });

      testWidgets('a chat the engine no longer shows is not a failed read', (
        tester,
      ) async {
        await pump(
          tester,
          const ChatScreen(id: 'conv-obi'),
          repo: _Repo()..gone = true,
          variant: variant,
        );
        expect(find.text('This chat isn’t available'), findsOneWidget);
        expect(find.text('Back to Messages'), findsOneWidget);
        expect(find.text('Couldn’t load this chat'), findsNothing);
      });

      testWidgets('without a restriction the strip is absent', (tester) async {
        await pump(
          tester,
          const ChatScreen(id: 'conv-obi'),
          repo: _Repo(),
          variant: variant,
        );
        expect(find.text('Ask for Review'), findsNothing);
      });

      testWidgets('a request shows the banner and accepting opens the chat', (
        tester,
      ) async {
        final repo = _Repo();
        await pump(
          tester,
          const ChatScreen(id: 'conv-request-akosua'),
          repo: repo,
          variant: variant,
        );
        expect(find.byType(RequestBanner), findsOneWidget);
        expect(find.byType(AppComposer), findsNothing);
        expect(find.text('Message request'), findsOneWidget);
        await tester.tap(find.text('Accept'));
        await tester.pumpAndSettle();
        expect(
          (await repo.inboxPage()).items.map((c) => c.id),
          contains('conv-request-akosua'),
        );
      });

      testWidgets('long press opens the actions and Delete marks it deleted', (
        tester,
      ) async {
        final repo = _Repo();
        await pump(
          tester,
          const ChatScreen(id: 'conv-obi'),
          repo: repo,
          variant: variant,
        );
        await tester.longPress(
          find.text(
            'Yes, I can do ivory with longer sleeves. Ready in five days.',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Reply'), findsOneWidget);
        expect(find.text('Copy'), findsOneWidget);
        expect(find.text('Delete for Everyone'), findsOneWidget);
        expect(find.text('Report'), findsNothing);
        await tester.tap(find.text('Delete for Everyone'));
        await tester.pumpAndSettle();
        expect(find.text('This message was deleted'), findsOneWidget);
      });

      testWidgets('a quick reaction stays on the message', (tester) async {
        await pump(
          tester,
          const ChatScreen(id: 'conv-obi'),
          repo: _Repo(),
          variant: variant,
        );
        await tester.longPress(
          find.text('Can you make it in ivory, with slightly longer sleeves?'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Report'), findsOneWidget);
        await tester.tap(find.text('🔥'));
        await tester.pumpAndSettle();
        expect(find.text('🔥'), findsOneWidget);
      });

      testWidgets('New Message lists people, picks one and shows states', (
        tester,
      ) async {
        await pump(
          tester,
          const NewMessageScreen(),
          repo: _Repo(),
          variant: variant,
        );
        expect(find.text('People You Follow'), findsOneWidget);
        expect(find.text('Create a Group'), findsOneWidget);
        await tester.tap(find.byType(PersonRow).first);
        await tester.pumpAndSettle();
        expect(find.text('To'), findsOneWidget);
        expect(find.byType(RecipientChip), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, 'zzq');
        await tester.pumpAndSettle();
        expect(find.text('No accounts match'), findsOneWidget);
        await pump(
          tester,
          const NewMessageScreen(),
          repo: _Repo()..failPeople = true,
          variant: variant,
        );
        expect(find.text('Couldn’t load results'), findsOneWidget);
      });
    });
  }
}
