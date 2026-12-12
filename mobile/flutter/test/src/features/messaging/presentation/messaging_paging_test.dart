import 'dart:async';

import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/realtime/data/realtime_client.dart';
import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// A socket that is always up and lets a test push frames.
class _UpClient implements RealtimeClient {
  final StreamController<RealtimeFrame> _frames =
      StreamController<RealtimeFrame>.broadcast();

  @override
  Stream<RealtimeFrame> get frames => _frames.stream;

  @override
  Stream<bool> get status => const Stream<bool>.empty();

  @override
  bool get connected => true;

  @override
  void Function() attach() => () {};

  @override
  bool send(Map<String, Object?> frame) => true;

  @override
  void Function() joinRoom(String liveId) => () {};

  void push(String type, Map<String, Object?> rest) =>
      _frames.add(RealtimeFrame(type, <String, Object?>{'t': type, ...rest}));
}

/// A repository whose inbox and thread hold more than one page.
class _Many extends ConversationRepositoryFake {
  final List<ConversationSummary> rows = <ConversationSummary>[
    for (var i = 0; i < 45; i++)
      ConversationSummary(
        id: 'row-$i',
        kind: ConversationKind.direct,
        title: 'Person $i',
        lastLine: 'hello $i',
        lastAt: DateTime(2026, 12).subtract(Duration(minutes: i)),
        avatarAssets: const <String>[],
      ),
  ];

  /// Newest first, as the API pages them.
  final List<Message> messages = <Message>[
    for (var i = 44; i >= 0; i--)
      Message(
        id: 'm$i',
        author: 'obi.nnamdi',
        kind: MessageKind.text,
        at: DateTime(2026, 12).add(Duration(minutes: i)),
        text: 'message $i',
      ),
  ];

  final List<String?> inboxAsked = <String?>[];
  final List<String?> messagesAsked = <String?>[];
  int failPages = 0;

  /// Holds the read of the thread page that this cursor opens until released.
  String? holdCursor;
  Completer<void>? release;

  @override
  Future<PagedPage<ConversationSummary>> inboxPage({String? cursor}) async {
    inboxAsked.add(cursor);
    if (cursor != null && failPages > 0) {
      failPages--;
      throw StateError('offline');
    }
    return pageOfList(rows, cursor);
  }

  @override
  Future<PagedPage<Message>> messagesPage(
    String conversationId, {
    String? cursor,
  }) async {
    messagesAsked.add(cursor);
    if (cursor != null && cursor == holdCursor) await release?.future;
    if (cursor != null && failPages > 0) {
      failPages--;
      throw StateError('offline');
    }
    return pageOfList(messages, cursor);
  }
}

void main() {
  void phone(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> boot(
    WidgetTester tester,
    Widget screen,
    _Many repo, {
    RealtimeClient? client,
  }) async {
    phone(tester);
    await tester.pumpApp(
      reducedMotion: true,
      screen,
      conversationRepository: repo,
      realtimeClient: client,
    );
    await tester.pumpAndSettle();
  }

  Future<void> drag(WidgetTester tester, double dy, {int times = 1}) async {
    for (var i = 0; i < times; i++) {
      await tester.drag(find.byType(Scrollable).first, Offset(0, dy));
      await tester.pumpAndSettle();
    }
  }

  group('the inbox', () {
    List<ConversationSummary> loaded(WidgetTester tester) =>
        ProviderScope.containerOf(
          tester.element(find.byType(MessagesScreen)),
        ).read(inboxProvider).requireValue.items;

    testWidgets('opens on the first page and reads the next near the end', (
      tester,
    ) async {
      final repo = _Many();
      await boot(tester, const MessagesScreen(), repo);
      expect(repo.inboxAsked, <String?>[null]);
      expect(find.text('Person 0'), findsOneWidget);

      await drag(tester, -3000, times: 6);
      expect(repo.inboxAsked, <String?>[null, '20', '40']);
      expect(find.text('Person 44'), findsOneWidget);
      final ids = loaded(tester).map((c) => c.id).toList();
      expect(ids, <String>[for (var i = 0; i < 45; i++) 'row-$i']);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a failed page shows Try Again and the retry loads it', (
      tester,
    ) async {
      final repo = _Many()..failPages = 1;
      await boot(tester, const MessagesScreen(), repo);
      await drag(tester, -3000, times: 3);
      expect(find.text('Try Again'), findsOneWidget);
      expect(loaded(tester), hasLength(20), reason: 'the loaded rows stay');

      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text('Try Again'), findsNothing);
      expect(repo.inboxAsked.where((c) => c == '20'), hasLength(2));
      expect(loaded(tester).length, greaterThan(20));
    });

    testWidgets('pull to refresh reads the first page again', (tester) async {
      final repo = _Many();
      await boot(tester, const MessagesScreen(), repo);
      await tester.fling(
        find.byType(Scrollable).first,
        const Offset(0, 500),
        1000,
      );
      await tester.pumpAndSettle();
      expect(repo.inboxAsked.where((c) => c == null), hasLength(2));
      expect(loaded(tester), hasLength(20));
    });

    testWidgets('a ping reads page one and keeps the pages scrolled through', (
      tester,
    ) async {
      final repo = _Many();
      final client = _UpClient();
      await boot(tester, const MessagesScreen(), repo, client: client);
      await drag(tester, -3000, times: 6);
      expect(loaded(tester), hasLength(45));

      repo.rows[0] = ConversationSummary(
        id: 'row-0',
        kind: ConversationKind.direct,
        title: 'Person 0',
        lastLine: 'a new line',
        lastAt: DateTime(2026, 12, 2),
        avatarAssets: const <String>[],
      );
      client.push('inbox.updated', <String, Object?>{});
      await tester.pumpAndSettle();
      expect(repo.inboxAsked.last, isNull);
      expect(loaded(tester), hasLength(45));
      expect(loaded(tester).first.lastLine, 'a new line');
    });
  });

  group('a thread', () {
    Finder bubble(int i) => find.text('message $i');

    testWidgets('opens on the newest page with the newest at the bottom', (
      tester,
    ) async {
      final repo = _Many();
      await boot(tester, const ChatScreen(id: 'conv-obi'), repo);
      expect(repo.messagesAsked.first, isNull);
      expect(bubble(44), findsOneWidget);
      expect(bubble(0), findsNothing);
      expect(
        tester.getBottomLeft(bubble(44)).dy,
        greaterThan(tester.getBottomLeft(bubble(43)).dy),
      );
      expect(find.byType(RefreshIndicator), findsNothing);
      expect(find.byType(CupertinoSliverRefreshControl), findsNothing);
    });

    testWidgets('scrolling up reads older pages and keeps the place', (
      tester,
    ) async {
      final repo = _Many()
        ..holdCursor = '40'
        ..release = Completer<void>();
      await boot(tester, const ChatScreen(id: 'conv-obi'), repo);
      expect(repo.messagesAsked, <String?>[null, '20']);

      // Up to the last page, whose read is held (its spinner never settles).
      for (var i = 0; i < 4; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 1500));
        await tester.pump(const Duration(milliseconds: 600));
      }
      expect(repo.messagesAsked, <String?>[null, '20', '40']);
      await tester.pump(const Duration(seconds: 3));
      final anchor = find.textContaining('message ').first;
      final text = tester.widget<Text>(anchor).data;
      final before = tester.getTopLeft(find.text(text!)).dy;

      repo.release!.complete();
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text(text)).dy,
        closeTo(before, 1),
        reason: 'the page above went in without moving the reader',
      );
      await drag(tester, 1500, times: 3);
      expect(bubble(0), findsOneWidget);
      expect(repo.messagesAsked, <String?>[null, '20', '40']);
    });

    testWidgets('a failed older page offers Try Again and retries it', (
      tester,
    ) async {
      final repo = _Many()..failPages = 1;
      await boot(tester, const ChatScreen(id: 'conv-obi'), repo);
      await drag(tester, 1500, times: 2);
      expect(find.text('Try Again'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text('Try Again'), findsNothing);
      expect(repo.messagesAsked.where((c) => c == '20'), hasLength(2));
    });

    testWidgets('a new message goes in at the bottom from the newest page', (
      tester,
    ) async {
      final repo = _Many();
      final client = _UpClient();
      await boot(
        tester,
        const ChatScreen(id: 'conv-obi'),
        repo,
        client: client,
      );
      final asked = repo.messagesAsked.length;

      repo.messages.insert(
        0,
        Message(
          id: 'm45',
          author: 'obi.nnamdi',
          kind: MessageKind.text,
          at: DateTime(2026, 12, 2),
          text: 'message 45',
        ),
      );
      client.push('inbox.updated', <String, Object?>{
        'conversation_id': 'conv-obi',
        'message_id': 'm45',
      });
      await tester.pumpAndSettle();
      expect(
        repo.messagesAsked.sublist(asked),
        <String?>[null],
        reason: 'one read of the newest page, not the whole thread',
      );
      expect(bubble(45), findsOneWidget);
      expect(bubble(44), findsOneWidget);
    });

    testWidgets('a sent message shows at the bottom without a re-read', (
      tester,
    ) async {
      final repo = _Many();
      await boot(tester, const ChatScreen(id: 'conv-obi'), repo);
      final asked = repo.messagesAsked.length;
      await tester.enterText(find.byType(EditableText), 'On my way');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(find.text('On my way'), findsOneWidget);
      expect(repo.messagesAsked, hasLength(asked));
    });
  });
}
