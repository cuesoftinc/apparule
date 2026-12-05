import 'dart:async';

import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/ui/chat_composer.dart';
import 'package:apparule/src/core/ui/conversation_row.dart' as ui;
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/messaging/presentation/new_message_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/pump_app.dart';
import '../../../../helpers/screen_variants.dart';

/// A fake whose reads can be held, emptied or failed per test.
class _Repo extends ConversationRepositoryFake {
  Completer<void>? hold;
  bool failInbox = false;
  bool emptyInbox = false;
  bool emptyRequests = false;
  bool failPeople = false;
  int failThreadAfter = -1;
  int _threadReads = 0;
  bool canSend = true;
  bool requestSent = false;

  @override
  Future<List<ConversationSummary>> inbox() async {
    await hold?.future;
    if (failInbox) throw StateError('inbox');
    return emptyInbox ? <ConversationSummary>[] : super.inbox();
  }

  @override
  Future<List<ConversationSummary>> requests() async =>
      emptyRequests ? <ConversationSummary>[] : super.requests();

  @override
  Future<List<MessagePerson>> people(String query) async {
    await hold?.future;
    if (failPeople) throw StateError('people');
    return super.people(query);
  }

  @override
  Future<ConversationThread> thread(String id) async {
    await hold?.future;
    if (failThreadAfter >= 0 && _threadReads++ >= failThreadAfter) {
      throw StateError('thread');
    }
    final t = await super.thread(id);
    return ConversationThread(
      summary: t.summary,
      members: t.members,
      messages: t.messages,
      memberAvatars: t.memberAvatars,
      memberNames: t.memberNames,
      memberCities: t.memberCities,
      canSend: canSend,
      requestSent: requestSent,
    );
  }
}

void main() {
  const frame = Size(393, 852);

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
    ScreenVariant? variant,
    bool settle = true,
  }) async {
    tester.view
      ..physicalSize = frame
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final v = variant ?? screenVariants.first;
    await tester.pumpApp(
      onPlatform(v.platform, screen),
      overrides: <Override>[
        conversationRepositoryProvider.overrideWith((ref) => repo),
      ],
      themeMode: v.mode,
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  for (final variant in screenVariants) {
    group('Messages (${variant.name})', () {
      testWidgets('inbox rows follow the Figma Inbox frame', (tester) async {
        await pump(
          tester,
          const MessagesScreen(),
          repo: _Repo(),
          variant: variant,
        );
        expect(tester.takeException(), isNull);
        final ios = variant.platform == TargetPlatform.iOS;
        // Figma frame y minus the 54 px status bar: the tools block starts
        // under the header and the first row at 214 - 54 = 160 (iOS).
        final search = tester.getRect(find.byType(TextField).first);
        expect(search.left, 16);
        expect(search.width, 361);
        final rows = find.byType(ui.ConversationRow);
        expect(rows, findsNWidgets(7));
        final first = tester.getRect(rows.first);
        expect(first.height, 72);
        expect(first.top, ios ? 160 : 190 - 24 + 0);
        expect(find.text('Nneka Obi'), findsOneWidget);
        expect(find.text('Chidi: I can bring the fabric'), findsOneWidget);
        expect(find.text('In progress · ₦45,000'), findsOneWidget);
        expect(find.text('Order'), findsNWidgets(3));
        expect(find.text('Primary'), findsOneWidget);
        expect(find.text('Requests'), findsOneWidget);
      });
    });
  }
}
