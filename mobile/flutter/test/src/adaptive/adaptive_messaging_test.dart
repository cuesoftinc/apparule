import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/conversation_row.dart';
import 'package:apparule/src/core/ui/header.dart' show AppHeaderAction;
import 'package:apparule/src/core/ui/recipient_chip.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/sheet.dart' show sheetCardWidth;
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/group_info_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/messaging/presentation/new_message_card.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

const List<Size> _windows = <Size>[
  Size(744, 1133),
  Size(1133, 744),
  Size(834, 1194),
];

/// Requests fails on the first read, then answers; the first thread read of
/// a request fails the same way.
class _Flaky extends ConversationRepositoryFake {
  int _requestCalls = 0;
  int _groupCalls = 0;

  @override
  Future<List<ConversationSummary>> requests() async {
    if (_requestCalls++ == 0) throw StateError('requests unavailable');
    return super.requests();
  }

  @override
  Future<GroupInfo> group(String id) async {
    if (_groupCalls++ == 0) throw StateError('group unavailable');
    return super.group(id);
  }
}

class _Empty extends ConversationRepositoryFake {
  @override
  Future<List<ConversationSummary>> requests() async =>
      const <ConversationSummary>[];
}

class _Gone extends ConversationRepositoryFake {
  @override
  Future<GroupInfo> group(String id) async =>
      throw NoAccessError('removed from the group');
}

class _CreateFails extends ConversationRepositoryFake {
  _CreateFails(this.error);

  final Error error;

  @override
  Future<ConversationSummary> create(
    List<String> usernames, {
    String? title,
  }) async => throw error;
}

/// Lets pictures decode (real time) and animations finish. The shimmer of a
/// loading picture never settles under `pumpAndSettle`.
Future<void> _settle(WidgetTester tester, [int frames = 10]) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 120)),
  );
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _open(
  WidgetTester tester,
  Size size,
  String route, {
  ConversationRepository? repo,
  SafetyRepository? safety,
}) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    conversationRepository: repo,
    safetyRepository: safety,
    preferences: <String, Object>{'capture_guide_seen': true},
    // The Home feed shimmers while its pictures decode, which never settles.
    settle: false,
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  routerOf(tester).go(route);
  await _settle(tester);
  expect(tester.takeException(), isNull);
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final target = find.text(text).hitTestable().first;
  await tester.ensureVisible(target);
  await _settle(tester);
  await tester.tap(target);
  await _settle(tester);
}

Future<void> _tapLabel(WidgetTester tester, String label) async {
  await tester.tap(find.bySemanticsLabel(label).last);
  await _settle(tester);
}

Finder _action(String label) => find.widgetWithText(AppHeaderAction, label);

Future<void> _tapAction(WidgetTester tester, String label) async {
  await tester.tap(_action(label));
  await _settle(tester);
}

Future<void> _openRequests(WidgetTester tester) => _tapText(tester, 'Requests');

Future<void> _startGroup(WidgetTester tester) async {
  await _tapLabel(tester, 'New message');
  await _tapText(tester, 'Create a Group');
}

Future<void> _pickTwo(WidgetTester tester) async {
  await _tapText(tester, 'Maison Adaora');
  await _tapText(tester, 'Iyabo Aso-Oke House');
}

Future<void> _openGroupInfo(WidgetTester tester) async {
  await tester.tap(find.textContaining('members').first);
  await _settle(tester);
}

/// A block closes the [blocked] chat and the newest other thread opens
/// beside the list on its own Material ground, so the pane is never empty
/// (C84).
void _expectBlockedChatClosed(WidgetTester tester, String blocked) {
  final chats = find.byType(ChatScreen);
  expect(chats, findsOneWidget);
  expect(tester.widget<ChatScreen>(chats).id, isNot(blocked));
  expect(
    find.descendant(of: chats, matching: find.byType(Material)),
    findsWidgets,
  );
}

/// The list's header and search run across the region beside the rail and
/// the state stands centred in it, never in a phone-width column (C84).
void _expectAcrossTheRegion(WidgetTester tester, Size size) {
  final page = tester.getRect(find.byType(MessagesScreen).last);
  expect(page.right, size.width, reason: 'the page reaches the right edge');
  expect(page.left, lessThanOrEqualTo(AdaptiveMetrics.railClearAndroid + 1));
  final search = tester.getRect(find.byType(SearchField));
  expect(search.width, greaterThan(page.width - 2 * 40 - 1));
  final state = tester.getCenter(find.byType(StateMessage));
  expect(state.dx, closeTo(page.center.dx, 1));
}

Rect _card(WidgetTester tester, String insideText) {
  final box = find
      .ancestor(of: find.text(insideText), matching: find.byType(ClipRRect))
      .first;
  return tester.getRect(box);
}

void main() {
  for (final size in _windows) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';
    group('iPad messaging extras at $name', () {
      testWidgets('requests: the list, the banner and the first request', (
        tester,
      ) async {
        await _open(tester, size, '/messages');
        await _openRequests(tester);
        expect(find.text('Keep payments in Apparule'), findsOneWidget);
        expect(find.text('Akosua Boateng'), findsWidgets);
        // From 840 the list stands beside the first request (C84); below it
        // the list is one page and a tap opens the request.
        final panes = size.width >= 840;
        expect(find.byType(SplitPanes), panes ? findsOneWidget : findsNothing);
        expect(find.byType(ChatScreen), panes ? findsOneWidget : findsNothing);
        if (!panes) {
          await tester.tap(find.byType(ConversationRow).first);
          await _settle(tester);
          expect(find.byType(ChatScreen), findsOneWidget);
        }
        expect(find.text('Accept'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('requests: tap a row, Accept moves it to Primary', (
        tester,
      ) async {
        await _open(tester, size, '/messages');
        await _openRequests(tester);
        await tester.tap(find.byType(ConversationRow).first);
        await _settle(tester);
        expect(find.byType(ChatScreen), findsOneWidget);
        await _tapText(tester, 'Accept');
        expect(find.text('Accept'), findsNothing);
        expect(find.text('No requests'), findsOneWidget);
        await _tapText(tester, 'Primary');
        expect(find.text('Akosua Boateng'), findsWidgets);
        expect(tester.takeException(), isNull);
      });

      testWidgets('requests: Decline removes the request', (tester) async {
        await _open(tester, size, '/messages');
        await _openRequests(tester);
        await tester.tap(find.byType(ConversationRow).first);
        await _settle(tester);
        await _tapText(tester, 'Decline');
        expect(find.text('Akosua Boateng'), findsNothing);
        expect(find.text('No requests'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('requests: empty runs the header across, the state centred', (
        tester,
      ) async {
        await _open(tester, size, '/messages', repo: _Empty());
        await _openRequests(tester);
        expect(find.text('No requests'), findsOneWidget);
        expect(find.byType(SplitPanes), findsNothing);
        _expectAcrossTheRegion(tester, size);
        expect(tester.takeException(), isNull);
      });

      testWidgets('requests: error says requests and Try Again retries', (
        tester,
      ) async {
        await _open(tester, size, '/messages', repo: _Flaky());
        await _openRequests(tester);
        expect(find.text('Couldn’t load your requests'), findsOneWidget);
        expect(find.byType(SplitPanes), findsNothing);
        _expectAcrossTheRegion(tester, size);
        await _tapText(tester, 'Try Again');
        expect(find.text('Couldn’t load your requests'), findsNothing);
        expect(find.text('Akosua Boateng'), findsWidgets);
        expect(tester.takeException(), isNull);
      });

      testWidgets('message actions: a centred 360 card, react and copy', (
        tester,
      ) async {
        await _open(tester, size, '/messages/conv-obi');
        await tester.longPress(find.text('Can you do it in ivory?').last);
        await _settle(tester);
        expect(find.text('Reply'), findsOneWidget);
        expect(find.text('Copy'), findsOneWidget);
        expect(find.text('Report'), findsOneWidget);
        final card = _card(tester, 'Reply');
        expect(card.width, 360);
        final chat = tester.getRect(find.byType(ChatScreen));
        expect(card.center.dx, closeTo(chat.center.dx, 1));
        expect(
          card.top,
          greaterThanOrEqualTo(size.height / 2 - card.height / 2 - 1),
        );
        await _tapText(tester, 'Copy');
        expect(find.text('Reply'), findsNothing);
        await _settle(tester, 40);

        await tester.longPress(find.text('Can you do it in ivory?').last);
        await _settle(tester);
        await tester.tap(find.bySemanticsLabel(RegExp('React')).first);
        await _settle(tester);
        expect(find.text('Reply'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('message actions: own message deletes for everyone', (
        tester,
      ) async {
        await _open(tester, size, '/messages/conv-obi');
        const own =
            'Yes, I can do ivory with longer sleeves. Ready in five days.';
        await tester.longPress(find.text(own).first);
        await _settle(tester);
        expect(find.text('Delete for Everyone'), findsOneWidget);
        expect(find.text('Report'), findsNothing);
        await _tapText(tester, 'Delete for Everyone');
        expect(find.text(own), findsNothing);
        expect(find.text('This message was deleted'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('message actions: a tap outside the card closes it', (
        tester,
      ) async {
        await _open(tester, size, '/messages/conv-obi');
        await tester.longPress(find.text('Can you do it in ivory?').last);
        await _settle(tester);
        expect(find.text('Reply'), findsOneWidget);
        await tester.tapAt(const Offset(8, 8));
        await _settle(tester);
        expect(find.text('Reply'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('new message: a centred card, pick, Chat opens the thread', (
        tester,
      ) async {
        await _open(tester, size, '/messages');
        await _tapLabel(tester, 'New message');
        expect(find.text('New Message'), findsOneWidget);
        final card = _card(tester, 'New Message');
        expect(card.width, closeTo(sheetCardWidth(size), 0.5));
        expect(card.center.dx, closeTo(size.width / 2, 1));
        expect(card.center.dy, closeTo(size.height / 2, 1));
        await _tapText(tester, 'Maison Adaora');
        expect(find.byType(RecipientChip), findsOneWidget);
        await _tapAction(tester, 'Chat');
        expect(find.text('New Message'), findsNothing);
        expect(find.byType(ChatScreen), findsOneWidget);
        expect(find.text('Maison Adaora'), findsWidgets);
        expect(tester.takeException(), isNull);
      });

      testWidgets('new message: scroll the people to the end and back', (
        tester,
      ) async {
        await _open(tester, size, '/messages');
        await _tapLabel(tester, 'New message');
        final list = find.descendant(
          of: find.byType(PeopleCard),
          matching: find.byType(ListView),
        );
        final position = tester
            .state<ScrollableState>(
              find
                  .descendant(of: list, matching: find.byType(Scrollable))
                  .first,
            )
            .position;
        expect(position.maxScrollExtent, greaterThan(0));
        await tester.drag(list.first, const Offset(0, -200));
        await tester.pump();
        expect(position.pixels, greaterThan(0));
        await tester.fling(list.first, const Offset(0, -2000), 4000);
        await _settle(tester);
        expect(position.pixels, closeTo(position.maxScrollExtent, 1));
        await tester.fling(list.first, const Offset(0, 3000), 4000);
        await _settle(tester);
        expect(position.pixels, 0);
        expect(tester.takeException(), isNull);
      });

      testWidgets('new message: a search with no match says so', (
        tester,
      ) async {
        await _open(tester, size, '/messages');
        await _tapLabel(tester, 'New message');
        await tester.enterText(
          find
              .descendant(
                of: find.byType(PeopleCard),
                matching: find.byType(EditableText),
              )
              .last,
          'zzzz',
        );
        await _settle(tester);
        expect(find.text('No accounts match'), findsOneWidget);
        await tester.tapAt(const Offset(8, 8));
        await _settle(tester);
        expect(find.text('New Message'), findsNothing);
      });

      testWidgets('new group: name it, pick two, Create opens the group', (
        tester,
      ) async {
        await _open(tester, size, '/messages');
        await _startGroup(tester);
        expect(find.text('New Group'), findsOneWidget);
        expect(find.text('Members (0 of 32)'), findsOneWidget);
        await _pickTwo(tester);
        expect(find.text('Members (2 of 32)'), findsOneWidget);
        expect(find.byType(RecipientChip), findsNWidgets(2));
        // Create stays muted until the group has a name.
        await tester.tap(_action('Create'));
        await _settle(tester);
        expect(find.text('New Group'), findsOneWidget);
        await tester.enterText(
          find
              .descendant(
                of: find.byType(PeopleCard),
                matching: find.byType(EditableText),
              )
              .first,
          'Atelier Fans Two',
        );
        await _settle(tester);
        await _tapAction(tester, 'Create');
        expect(find.text('New Group'), findsNothing);
        expect(find.byType(ChatScreen), findsOneWidget);
        expect(find.text('Atelier Fans Two'), findsWidgets);
        expect(tester.takeException(), isNull);
      });

      testWidgets('new group: Back returns to New Message with the picks', (
        tester,
      ) async {
        await _open(tester, size, '/messages');
        await _startGroup(tester);
        await _pickTwo(tester);
        await _tapLabel(tester, 'Back');
        expect(find.text('New Message'), findsOneWidget);
        expect(find.byType(RecipientChip), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      });

      testWidgets('new group: a failed create shows the error banner', (
        tester,
      ) async {
        await _open(
          tester,
          size,
          '/messages',
          repo: _CreateFails(StateError('offline')),
        );
        await _startGroup(tester);
        await _pickTwo(tester);
        await tester.enterText(
          find
              .descendant(
                of: find.byType(PeopleCard),
                matching: find.byType(EditableText),
              )
              .first,
          'Atelier Fans',
        );
        await _settle(tester);
        await _tapAction(tester, 'Create');
        expect(find.text('Couldn’t create the group'), findsOneWidget);
        expect(find.text('New Group'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('new group: an age-limited account sees the follow rule', (
        tester,
      ) async {
        await _open(
          tester,
          size,
          '/messages',
          repo: _CreateFails(NoAccessError('age_band')),
        );
        await _startGroup(tester);
        await _pickTwo(tester);
        await tester.enterText(
          find
              .descendant(
                of: find.byType(PeopleCard),
                matching: find.byType(EditableText),
              )
              .first,
          'Atelier Fans',
        );
        await _settle(tester);
        await _tapAction(tester, 'Create');
        expect(find.text('You can only add people you follow'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('group info: opens from the header, mute and scroll', (
        tester,
      ) async {
        await _open(tester, size, '/messages/conv-atelier-fans');
        await _openGroupInfo(tester);
        expect(find.byType(GroupInfoScreen), findsOneWidget);
        expect(find.text('Group Info'), findsOneWidget);
        expect(find.text('Add People'), findsOneWidget);
        expect(find.text('Mute Notifications'), findsOneWidget);
        expect(find.text('Group owner'), findsOneWidget);
        final toggle = find.byType(AppSwitch);
        expect(tester.widget<AppSwitch>(toggle).value, isFalse);
        await tester.tap(toggle);
        await _settle(tester);
        expect(tester.widget<AppSwitch>(toggle).value, isTrue);
        await tester.scrollUntilVisible(
          find.text('Report Group'),
          200,
          scrollable: find.descendant(
            of: find.byType(GroupInfoScreen),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.text('Report Group'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('group info: a member menu opens as a card', (tester) async {
        await _open(tester, size, '/messages/conv-atelier-fans');
        await _openGroupInfo(tester);
        await tester.tap(find.bySemanticsLabel('Member options').first);
        await _settle(tester);
        expect(find.text('View Profile'), findsOneWidget);
        expect(find.text('Report'), findsOneWidget);
        final card = _card(tester, 'View Profile');
        expect(card.width, 360);
        expect(card.center.dx, closeTo(size.width / 2, 1));
        await tester.tapAt(const Offset(8, 8));
        await _settle(tester);
        expect(find.text('View Profile'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'a chat closed by a block gives its pane to the next thread',
        skip: !WindowClass.of(size).isExpanded,
        (tester) async {
          await _open(tester, size, '/messages/conv-obi');
          await tester.tap(find.bySemanticsLabel('More options').last);
          await _settle(tester);
          await _tapText(tester, 'Report');
          await _tapText(tester, 'Spam or scam');
          await _tapText(tester, 'Submit Report');
          await _tapText(tester, 'Block Obiageli Nnamdi');
          await tester.tap(
            find
                .byWidgetPredicate(
                  (w) => w is Text && w.data == 'Block Obiageli Nnamdi',
                )
                .last,
          );
          await _settle(tester, 3);
          // The toast outlives the chat pane the block closed.
          expect(find.text('You blocked @obi.nnamdi'), findsOneWidget);
          await _settle(tester);
          _expectBlockedChatClosed(tester, 'conv-obi');
        },
      );

      testWidgets(
        "a chat's direct Block toasts once the pane closes and tells staff "
        'it came from the conversation',
        skip: !WindowClass.of(size).isExpanded,
        (tester) async {
          final safety = SafetyRepositoryFake();
          await _open(tester, size, '/messages/conv-obi', safety: safety);
          await tester.tap(find.bySemanticsLabel('More options').last);
          await _settle(tester);
          await _tapText(tester, 'Block');
          await tester.tap(
            find
                .byWidgetPredicate(
                  (w) => w is Text && w.data == 'Block Obiageli Nnamdi',
                )
                .last,
          );
          await _settle(tester, 3);
          expect(find.text('You blocked @obi.nnamdi'), findsOneWidget);
          _expectBlockedChatClosed(tester, 'conv-obi');
          final from = safety.blockSources.single.from;
          expect(from?.kind, ReportSubjectKind.conversation);
          expect(from?.id, 'conv-obi');
        },
      );

      testWidgets('group info: a member Report then Block names them', (
        tester,
      ) async {
        await _open(tester, size, '/messages/conv-atelier-fans');
        await _openGroupInfo(tester);
        final names = find.descendant(
          of: find.byType(GroupInfoScreen),
          matching: find.byType(Text),
        );
        expect(names, findsWidgets);
        await tester.tap(find.bySemanticsLabel('Member options').first);
        await _settle(tester);
        await _tapText(tester, 'Report');
        await _tapText(tester, 'Spam or scam');
        await _tapText(tester, 'Submit Report');
        // The Sent state's Block carries a display name, never a handle.
        final block = find.byWidgetPredicate(
          (w) => w is Text && (w.data ?? '').startsWith('Block '),
        );
        expect(block, findsWidgets);
        final label = tester.widget<Text>(block.first).data!;
        expect(label, isNot(contains('.')));
        expect(label, isNot(matches(RegExp(r'^Block [a-z0-9_]+$'))));
      });

      testWidgets('group info: Add People adds someone to the group', (
        tester,
      ) async {
        await _open(tester, size, '/messages/conv-atelier-fans');
        await _openGroupInfo(tester);
        await _tapText(tester, 'Add People');
        expect(find.byType(PeopleCard), findsOneWidget);
        await _tapText(tester, 'Maison Adaora');
        await _tapAction(tester, 'Add');
        expect(find.byType(PeopleCard), findsNothing);
        expect(
          find.descendant(
            of: find.byType(GroupInfoScreen),
            matching: find.text('Maison Adaora'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('5 members'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('group info: Back returns to the thread', (tester) async {
        await _open(tester, size, '/messages/conv-atelier-fans');
        await _openGroupInfo(tester);
        await _tapLabel(tester, 'Back');
        expect(find.byType(GroupInfoScreen), findsNothing);
        expect(find.byType(ChatScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('group info: Leave Group returns to Messages', (
        tester,
      ) async {
        await _open(tester, size, '/messages/conv-atelier-fans');
        await _openGroupInfo(tester);
        await tester.scrollUntilVisible(
          find.text('Leave Group'),
          200,
          scrollable: find.descendant(
            of: find.byType(GroupInfoScreen),
            matching: find.byType(Scrollable),
          ),
        );
        await _tapText(tester, 'Leave Group');
        expect(find.byType(GroupInfoScreen), findsNothing);
        expect(find.text('Atelier Fans'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('group info: error retries, no access goes back', (
        tester,
      ) async {
        await _open(
          tester,
          size,
          '/messages/conv-atelier-fans',
          repo: _Flaky(),
        );
        await _openGroupInfo(tester);
        expect(find.text('Couldn’t load this group'), findsOneWidget);
        await _tapText(tester, 'Try Again');
        expect(find.text('Couldn’t load this group'), findsNothing);
        expect(find.text('Mute Notifications'), findsOneWidget);
      });

      testWidgets('group info: no longer in the group', (tester) async {
        await _open(tester, size, '/messages/conv-atelier-fans', repo: _Gone());
        await _openGroupInfo(tester);
        expect(find.text('You’re no longer in this group'), findsOneWidget);
        await _tapText(tester, 'Back to Messages');
        expect(find.byType(GroupInfoScreen), findsNothing);
        expect(find.text('Messages'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
