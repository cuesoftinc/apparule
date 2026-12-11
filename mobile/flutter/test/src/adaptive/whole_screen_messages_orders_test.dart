import 'dart:async';

import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/orders/presentation/pad/order_detail_pad.dart';
import 'package:apparule/src/features/orders/presentation/pad/request_layout.dart';
import 'package:apparule/src/features/profile/data/notification_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_split.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';
import 'adaptive_orders_cases.dart';
import 'pad_layout_checks.dart';
import 'whole_screen.dart';

// The C84 lock for Messages, Notifications, Orders and Request an Outfit:
// every screen, sheet and state of the family uses the whole iPad window
// in portrait and landscape. A loaded page (list beside its detail, a
// card over the panes, a picture beside a step) leaves no blank band
// wider than the page margin; a Loading, Empty or Error state runs its
// header across the region and stands centred in it, never in the phone
// column with blank bands either side. Every page also keeps its titles
// whole, its buttons at their designed size, its looks uncropped, the room
// beside a full-bleed picture filled, and one Back on the window.

const List<({String name, Size size})> _sizes = <({String name, Size size})>[
  (name: '744x1133', size: Size(744, 1133)),
  (name: '1133x744', size: Size(1133, 744)),
  (name: '820x1180', size: Size(820, 1180)),
  (name: '1180x820', size: Size(1180, 820)),
  (name: '1024x1366', size: Size(1024, 1366)),
  (name: '1366x1024', size: Size(1366, 1024)),
];

enum _Mode { loaded, loading, empty, error }

Future<List<T>> _list<T>(_Mode mode, Future<List<T>> Function() loaded) =>
    switch (mode) {
      _Mode.loaded => loaded(),
      _Mode.loading => Completer<List<T>>().future,
      _Mode.empty => Future<List<T>>.value(<T>[]),
      _Mode.error => Future<List<T>>.error(StateError('offline')),
    };

class _Conversations extends ConversationRepositoryFake {
  _Conversations(this.mode, {this.threads = _Mode.loaded});

  final _Mode mode;
  final _Mode threads;

  @override
  Future<List<ConversationSummary>> inbox() => _list(mode, super.inbox);

  @override
  Future<List<ConversationSummary>> requests() => _list(mode, super.requests);

  @override
  Future<ConversationThread> thread(String id) => switch (threads) {
    _Mode.loading => Completer<ConversationThread>().future,
    _Mode.error => Future<ConversationThread>.error(StateError('offline')),
    _ => super.thread(id),
  };
}

class _Notifications extends NotificationRepositoryFake {
  _Notifications(this.mode);

  final _Mode mode;

  @override
  Future<List<AppNotification>> notifications() =>
      _list(mode, super.notifications);
}

/// Lets fakes answer and pictures decode; skeletons never settle.
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 120)),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Future<void> _boot(
  WidgetTester tester,
  Size size,
  String route, {
  ConversationRepositoryFake? conversations,
  NotificationRepositoryFake? notifications,
  SafetyRepositoryFake? safety,
  double textScale = 1,
}) async {
  useWindow(tester, size, textScale: textScale);
  await pumpBootedApp(
    tester,
    settle: false,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    conversationRepository: conversations,
    notificationRepository: notifications,
    safetyRepository: safety,
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  await _settle(tester);
  routerOf(tester).go(route);
  await _settle(tester);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder.hitTestable().first);
  await _settle(tester);
}

/// A screen of the family, how to reach it, and whether it is a state.
class _Page {
  const _Page(
    this.name,
    this.open, {
    this.state = false,
    this.nested = false,
    this.fills,
    this.looks = false,
    this.inPane,
    this.media = false,
    this.centredPost,
  });

  final String name;
  final Future<void> Function(WidgetTester tester, Size size) open;
  final bool state;

  /// A page opened from the order inside its pane, with its own Back.
  final bool nested;

  /// The page of set content that must fill its height, if any.
  final Finder Function()? fills;

  /// The page shows a large look the picture checks must read.
  final bool looks;

  /// A Loading, Empty or Error state centred in its pane (the order pane,
  /// the step beside the picture): the pane it stands in.
  final Finder Function()? inPane;

  /// A full-bleed picture fills one side of the window: the room beside it
  /// is checked by [expectBesideMediaFilled], not the window's bands.
  final bool media;

  /// The post beside the list, centred in its pane as the Figma master
  /// draws it (958:24964): the post, whose centring replaces the right band.
  final Finder Function()? centredPost;
}

/// The state messages a pane can show.
final Finder _stateMessage = find.byWidgetPredicate(
  (w) => w is StateMessage || w is EmptyStateBody,
);

/// Fails unless the state stands centred in [pane].
void _expectCentredIn(WidgetTester tester, Finder pane, String reason) {
  expect(pane, findsWidgets, reason: '$reason: the pane');
  expect(_stateMessage, findsWidgets, reason: '$reason: the state');
  final box = tester.getRect(pane.last);
  expect(
    tester.getCenter(_stateMessage.last).dx,
    closeTo(box.center.dx, 2),
    reason: '$reason: the state is centred in its pane ($box)',
  );
}

/// Fails unless the post stands centred in the pane beside the list.
void _expectPostCentred(WidgetTester tester, Finder post, String reason) {
  expect(post, findsOneWidget, reason: '$reason: the post');
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  final list = tester.getRect(find.byType(NotificationsScreen).last);
  final pane = Rect.fromLTRB(
    list.right,
    0,
    window.width - AdaptiveMetrics.splitEndGap,
    window.height,
  );
  expect(
    tester.getRect(post).center.dx,
    closeTo(pane.center.dx, 2),
    reason: '$reason: the post is centred in its pane ($pane)',
  );
}

final List<_Page> _messaging = <_Page>[
  _Page('Messages', (t, s) => _boot(t, s, '/messages')),
  _Page('Message Requests', (t, s) async {
    await _boot(t, s, '/messages');
    await _tap(t, find.text('Requests'));
  }),
  _Page('Message Actions', (t, s) async {
    await _boot(t, s, '/messages/conv-obi');
    await t.longPress(find.text('Can you do it in ivory?').last);
    await _settle(t);
  }),
  _Page('Chat', (t, s) => _boot(t, s, '/messages/conv-obi')),
  _Page('Group Chat', (t, s) => _boot(t, s, '/messages/conv-atelier-fans')),
  _Page('Group Info', (t, s) async {
    await _boot(t, s, '/messages/conv-atelier-fans');
    await _tap(t, find.textContaining('members'));
  }),
  _Page('Chat Request', (t, s) => _boot(t, s, '/messages/conv-request-akosua')),
  _Page(
    'Chat Loading',
    (t, s) => _boot(
      t,
      s,
      '/messages/conv-obi',
      conversations: _Conversations(_Mode.loaded, threads: _Mode.loading),
    ),
  ),
  _Page(
    'Messaging Restricted',
    (t, s) => _boot(
      t,
      s,
      '/messages/conv-obi',
      safety: SafetyRepositoryFake(
        restriction: MessagingRestriction(until: DateTime(2027, 1, 10)),
      ),
    ),
  ),
  _Page('New Message Route', (t, s) => _boot(t, s, '/messages/new')),
  _Page('New Message', (t, s) async {
    await _boot(t, s, '/messages');
    await _tap(t, find.bySemanticsLabel('New message'));
  }),
  _Page('New Group', (t, s) async {
    await _boot(t, s, '/messages');
    await _tap(t, find.bySemanticsLabel('New message'));
    await _tap(t, find.text('Create a Group'));
  }),
  _Page(
    'Messages Loading',
    (t, s) =>
        _boot(t, s, '/messages', conversations: _Conversations(_Mode.loading)),
  ),
  for (final mode in <_Mode>[_Mode.empty, _Mode.error]) ...<_Page>[
    _Page(
      'Messages ${mode.name}',
      (t, s) => _boot(t, s, '/messages', conversations: _Conversations(mode)),
      state: true,
    ),
    _Page('Message Requests ${mode.name}', (t, s) async {
      await _boot(t, s, '/messages', conversations: _Conversations(mode));
      await _tap(t, find.text('Requests'));
    }, state: true),
  ],
  _Page(
    'Notifications',
    (t, s) => _boot(t, s, '/notifications'),
    fills: () => find.byType(NotificationsSplit),
    centredPost: () => find.byType(PostDetailScreen),
  ),
  _Page(
    'Notifications Loading',
    (t, s) => _boot(
      t,
      s,
      '/notifications',
      notifications: _Notifications(_Mode.loading),
    ),
    centredPost: () => find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_PostSkeleton',
    ),
  ),
  for (final mode in <_Mode>[_Mode.empty, _Mode.error])
    _Page(
      'Notifications ${mode.name}',
      (t, s) =>
          _boot(t, s, '/notifications', notifications: _Notifications(mode)),
      state: true,
    ),
];

/// The Orders family's frames that are a state alone in the region.
const Set<String> _orderStates = <String>{'7c', '7d'};

/// The order's own pages inside its pane: details and the dispute.
const Set<String> _orderNested = <String>{'7s', '7t', '7u'};

/// The frames that show a large look: the order pages and the request
/// steps beside their picture.
const Set<String> _orderLooks = <String>{
  '7i',
  '7j',
  '7k',
  '7l',
  '7m',
  '7n',
  '7o',
  '7p',
  '7q',
  '7r',
  '7s',
  '7t',
  '7u',
  '7y',
  '7ae',
  '7ag',
  '7ak',
};

/// The Request an Outfit frames: the requested look fills one side.
bool _isRequest(String code) =>
    const <String>{
      '7y',
      '7z',
      '7ae',
      '7af',
      '7ag',
      '7ah',
      '7ai',
      '7aj',
      '7ak',
    }.contains(code) ||
    _requestStates.contains(code);

/// The Request an Outfit step states, centred in the step beside the look.
const Set<String> _requestStates = <String>{'7aa', '7ab', '7ac'};

/// The order's Error and No Access, centred in the order's pane.
const Set<String> _orderPaneStates = <String>{'7w', '7x'};

/// The order pages (each state, details, the dispute, loading): a page of
/// set content that must fill its pane's height, never stop half way.
const Set<String> _orderPages = <String>{
  '7i',
  '7j',
  '7k',
  '7l',
  '7m',
  '7n',
  '7o',
  '7p',
  '7q',
  '7r',
  '7s',
  '7t',
  '7u',
  '7v',
};

/// Step 2 lists the look's fabric and colour above its fields, so on a
/// landscape window its button sits below the fold: the page is read at the
/// end of the step, where the button spans the pane.
const Set<String> _scrolledToEnd = <String>{'7ae', '7af'};

final List<_Page> _pages = <_Page>[
  ..._messaging,
  for (final c in ordersCases)
    _Page(
      '${c.code} ${c.name}',
      _scrolledToEnd.contains(c.code)
          ? (t, s) async {
              await c.open(t, s);
              await t.drag(
                find.byKey(RequestPadLayout.stepKey),
                const Offset(0, -2000),
              );
              await t.pumpAndSettle();
            }
          : c.open,
      state: _orderStates.contains(c.code),
      nested: _orderNested.contains(c.code),
      looks: _orderLooks.contains(c.code),
      media: _isRequest(c.code),
      inPane: _orderPaneStates.contains(c.code)
          ? () => find.byWidgetPredicate(
              (w) => w is OrderDetailPad || w is PadOrderDetailSkeleton,
            )
          : c.code == '7ab' || c.code == '7ac'
          ? () => find.byKey(RequestPadLayout.stepKey)
          : null,
      fills: _orderPages.contains(c.code)
          ? () => find.byWidgetPredicate(
              (w) => w is OrderDetailPad || w is PadOrderDetailSkeleton,
            )
          : null,
    ),
];

void main() {
  setUpAll(loadPadFonts);
  // The owner's iPad first (the floating iOS rail), then Android tablets'
  // docked rail at the iPad mini sizes.
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    final sizes = platform == TargetPlatform.iOS ? _sizes : _sizes.take(2);
    for (final size in sizes) {
      group('${platform.name} ${size.name}', () {
        for (final page in _pages) {
          testWidgets('${page.name} uses the whole window', (tester) async {
            debugDefaultTargetPlatformOverride = platform;
            WidgetsApp.debugAllowBannerOverride = false;
            addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
            try {
              await page.open(tester, size.size);
              expect(tester.takeException(), isNull);
              if (page.state) {
                expectRegionState(
                  tester,
                  state: find.byType(StateMessage),
                  reason: page.name,
                );
              } else if (page.inPane case final pane?
                  when pane().evaluate().isNotEmpty) {
                _expectCentredIn(tester, pane(), page.name);
              } else if (page.inPane != null) {
                // The list failed too: its state stands across the region.
                expectRegionState(
                  tester,
                  state: _stateMessage,
                  reason: page.name,
                );
              } else if (!page.media) {
                final post = page.centredPost?.call();
                final beside = post != null && post.evaluate().isNotEmpty;
                await expectWholeScreen(
                  tester,
                  reason: page.name,
                  right: !beside,
                  // Group Info's rows take the 20 side inset in a pane that
                  // ends 16 from the edge: 4 more than the old 16 rows.
                  inset: page.name == 'Group Info'
                      ? AppLayoutTokens.pageMargin - AppSpaceTokens.s16
                      : 0,
                );
                if (beside) _expectPostCentred(tester, post, page.name);
              }
              await expectPadLayout(
                tester,
                reason: page.name,
                nested: page.nested,
                looks: page.looks,
              );
              if (page.fills case final fills?) {
                await expectPageFillsHeight(
                  tester,
                  fills(),
                  reason: page.name,
                );
              }
              if (page.name == 'Group Info') {
                expectGroupRowsAligned(tester, reason: page.name);
              }
            } finally {
              debugDefaultTargetPlatformOverride = null;
            }
          });
        }
      });
    }
  }
  for (final size in <Size>[_sizes[0].size, _sizes[1].size]) {
    group('${size.width.toInt()}x${size.height.toInt()} at 2x text', () {
      for (final page in _pages) {
        testWidgets('${page.name} lays out', (tester) async {
          await page.open(tester, size);
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          await _settle(tester);
          expect(tester.takeException(), isNull);
        });
      }
    });
  }
}
