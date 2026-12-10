import 'dart:async';

import 'package:apparule/src/core/ui/typing_bubble.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/realtime/data/realtime_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// A socket that is always up and lets a test push frames and read what the
/// screen sent.
class _UpClient implements RealtimeClient {
  final StreamController<RealtimeFrame> _frames =
      StreamController<RealtimeFrame>.broadcast();
  final List<Map<String, Object?>> sent = <Map<String, Object?>>[];
  int attached = 0;

  @override
  Stream<RealtimeFrame> get frames => _frames.stream;

  @override
  Stream<bool> get status => const Stream<bool>.empty();

  @override
  bool get connected => true;

  @override
  void Function() attach() {
    attached++;
    return () => attached--;
  }

  @override
  bool send(Map<String, Object?> frame) {
    sent.add(frame);
    return true;
  }

  @override
  void Function() joinRoom(String liveId) => () {};

  void push(String type, Map<String, Object?> rest) =>
      _frames.add(RealtimeFrame(type, <String, Object?>{'t': type, ...rest}));
}

void main() {
  testWidgets('typing frames show the bubble, and our own typing is sent', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = _UpClient();
    await tester.pumpApp(
      reducedMotion: true,
      const ChatScreen(id: 'conv-obi'),
      conversationRepository: ConversationRepositoryFake(),
      realtimeClient: client,
    );
    await tester.pumpAndSettle();
    expect(client.attached, 1);
    expect(find.byType(TypingBubble), findsNothing);

    // Another conversation's typing is not ours.
    client.push('typing', <String, Object?>{
      'conversation_id': 'elsewhere',
      'account_id': 'a2',
    });
    await tester.pump();
    expect(find.byType(TypingBubble), findsNothing);

    client.push('typing', <String, Object?>{
      'conversation_id': 'conv-obi',
      'account_id': 'a2',
    });
    await tester.pump();
    await tester.pump();
    expect(find.byType(TypingBubble), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(find.byType(TypingBubble), findsNothing);

    await tester.enterText(find.byType(EditableText), 'Hel');
    await tester.enterText(find.byType(EditableText), 'Hello');
    expect(client.sent, <Map<String, Object?>>[
      <String, Object?>{'t': 'typing', 'conversation_id': 'conv-obi'},
    ]);

    await tester.pumpWidget(const SizedBox());
    expect(client.attached, 0);
  });
}
