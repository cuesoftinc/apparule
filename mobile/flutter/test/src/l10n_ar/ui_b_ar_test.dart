import 'dart:typed_data';

import 'package:apparule/l10n/generated/app_localizations_ar.dart';
import 'package:apparule/src/core/ui/action_row.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/broadcast_parts.dart';
import 'package:apparule/src/core/ui/comment_row.dart';
import 'package:apparule/src/core/ui/conversation_row.dart';
import 'package:apparule/src/core/ui/cover_picker.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/live_badge.dart';
import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/ui/post_card.dart';
import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/request_banner.dart';
import 'package:apparule/src/core/ui/story_progress_bar.dart';
import 'package:apparule/src/core/ui/story_viewer_header.dart';
import 'package:apparule/src/core/ui/trim_bar.dart';
import 'package:apparule/src/core/ui/viewer_count_chip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';

const Locale _ar = Locale('ar');

final ImageProvider<Object> _pixel = MemoryImage(
  Uint8List.fromList(const <int>[
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xde, 0x00, 0x00, 0x00,
    0x0c, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0xe8, 0xe8, 0xe8, 0x00,
    0x00, 0x03, 0x34, 0x01, 0x99, 0xc1, 0xac, 0xc0, 0xb1, 0x00, 0x00, 0x00,
    0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
  ]),
);

void main() {
  final ar = AppLocalizationsAr();

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpApp(
    SizedBox(width: 393, height: 852, child: child),
    locale: _ar,
    reducedMotion: true,
  );

  void gone(Iterable<String> english) {
    for (final text in english) {
      expect(find.text(text), findsNothing, reason: 'text "$text"');
      expect(
        find.bySemanticsLabel(text),
        findsNothing,
        reason: 'label "$text"',
      );
    }
  }

  void present(Iterable<String> arabic) {
    for (final text in arabic) {
      expect(
        find.text(text).evaluate().isNotEmpty ||
            find.bySemanticsLabel(text).evaluate().isNotEmpty,
        isTrue,
        reason: 'missing "$text"',
      );
    }
  }

  testWidgets('feed post card and its action row read in Arabic', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      SingleChildScrollView(
        child: FeedPost(
          authorName: 'Atelier Ifeoma',
          media: const SizedBox(height: 200),
          caption: 'Cut to your measure',
          age: '19 hours ago',
          following: false,
          likeCount: '4.7k',
          onFollow: () {},
          onLike: () {},
          onComment: () {},
          onRepost: () {},
          onShare: () {},
          onSave: () {},
        ),
      ),
    );
    gone(<String>['Follow', 'Follow Atelier Ifeoma', 'Like', 'Repost', 'Save']);
    present(<String>[
      ar.reelsFollow,
      ar.uiBFollowName('Atelier Ifeoma'),
      ar.reelsLike,
      ar.reelsRepost,
      ar.reelsSave,
    ]);
    expect(ar.reelsLike, isNot('Like'));
    semantics.dispose();
  });

  testWidgets('sponsored feed post and post card in Arabic', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      SingleChildScrollView(
        child: Column(
          children: <Widget>[
            const FeedPost(
              kind: FeedPostKind.sponsored,
              authorName: 'Atelier Ifeoma',
              media: SizedBox(height: 100),
              caption: 'Cut to your measure',
              age: '19 hours ago',
            ),
            PostCard(
              username: 'ifeoma',
              media: <ImageProvider<Object>>[_pixel],
              liked: false,
              saved: false,
              likeCount: 1234,
              caption: 'Cut to your measure',
              commentCount: 5,
              onProfileTap: () {},
            ),
          ],
        ),
      ),
    );
    gone(<String>['1,234 likes', 'View all 5 comments']);
    present(<String>[
      ar.homeStorySponsored,
      ar.uiBLikeCount('1,234'),
      ar.postViewAllComments(5),
    ]);
    semantics.dispose();
  });

  testWidgets('action row labels in Arabic', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      ActionRow(
        liked: true,
        saved: true,
        likeCount: 128,
        onToggleLike: () {},
        onToggleSave: () {},
        onComment: () {},
        onShare: () {},
      ),
    );
    gone(<String>['Unlike', 'Remove from saved']);
    present(<String>[ar.reelsUnlike, ar.reelsUnsave]);
    expect(
      find.bySemanticsLabel(RegExp(r'^Liked\. ')),
      findsNothing,
    );
    expect(find.bySemanticsLabel(RegExp(r'likes$')), findsNothing);
    semantics.dispose();
  });

  testWidgets('comment row in Arabic', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      CommentRow(
        name: 'Ada',
        image: null,
        text: 'Lovely',
        age: '2h',
        kind: CommentKind.author,
        likeCount: '3',
        onLike: () {},
        onReply: () {},
        onAuthor: () {},
      ),
    );
    gone(<String>['Author', 'Reply', 'Like comment', 'View Ada profile']);
    present(<String>[
      ar.commentsAuthorTag,
      ar.commentsReply,
      ar.commentsLikeLabel,
      ar.feedViewProfile('Ada'),
    ]);
    semantics.dispose();
  });

  testWidgets('message bubble and chat composer in Arabic', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      Column(
        children: <Widget>[
          MessageBubble(
            side: MessageSide.sent,
            kind: MessageKind.text,
            text: 'Hi',
            delivery: MessageDelivery.failed,
            onRetry: () {},
          ),
          AppComposer(
            controller: TextEditingController(),
            onSend: (_) {},
            hint: ar.chatComposerHint,
          ),
          AppComposer(
            controller: TextEditingController(),
            onSend: (_) {},
            hint: ar.chatComposerHint,
            disabledHint: ar.chatComposerBlocked,
            state: AppComposerState.disabled,
          ),
        ],
      ),
    );
    gone(<String>['Not sent. Tap to retry', 'Retry', 'Message']);
    expect(find.text('You can’t message this account'), findsNothing);
    present(<String>[ar.chatNotSent, ar.screenRetry]);
    final hints = tester
        .widgetList<TextField>(find.byType(TextField))
        .map((f) => f.decoration!.hintText)
        .toList();
    expect(hints, contains(ar.chatComposerHint));
    expect(hints, contains(ar.chatComposerBlocked));
    semantics.dispose();
  });

  testWidgets('conversation row, story and live parts in Arabic', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      Column(
        children: <Widget>[
          ConversationRow(
            kind: ConversationKind.order,
            name: 'Ada',
            preview: 'Hi',
            time: '2m',
            unread: true,
            onPressed: () {},
          ),
          const StoryProgressBar(count: 3, current: 1),
          const ViewerCountChip(count: '1.2k'),
          const LiveBadge(kind: LiveBadgeKind.replay),
          BroadcastControlBar(
            microphoneOn: true,
            cameraOn: false,
            onMicrophone: () {},
            onCamera: () {},
            onEnd: () {},
          ),
        ],
      ),
    );
    gone(<String>[
      'Order',
      'Ada, Hi, 2m, unread',
      'Story 2 of 3',
      '1.2k watching',
      'Replay',
      'Mute microphone',
      'Turn camera on',
      'End',
    ]);
    present(<String>[
      ar.messagesOrderTag,
      ar.uiBConversationUnread('Ada', 'Hi', '2m'),
      ar.uiBStoryProgress(2, 3),
      ar.uiBWatching('1.2k'),
      ar.liveViewerReplay,
      ar.uiBMuteMic,
      ar.uiBCameraOn,
      ar.broadcastEnd,
    ]);
    semantics.dispose();
  });

  testWidgets('story header, request banner, trim and cover in Arabic', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      SingleChildScrollView(
        child: Column(
          children: <Widget>[
            StoryViewerHeader(
              name: 'Ada',
              image: null,
              age: '2h',
              onMenu: () {},
              onClose: () {},
            ),
            RequestBanner(title: 'Ada', onAccept: () {}, onDecline: () {}),
            TrimBar(
              start: 0.1,
              end: 0.6,
              clip: const Duration(seconds: 20),
              onChanged: (_, _) {},
            ),
            CoverPicker(
              frames: const <ImageProvider<Object>?>[null, null],
              selected: 0,
              onSelect: (_) {},
              onUpload: () {},
            ),
          ],
        ),
      ),
    );
    gone(<String>[
      'More',
      'Close',
      'Accept',
      'Decline',
      'You do not follow each other',
      'Declining mutes this person for 30 days.',
      'Trim start',
      'Cover',
      'Pick a frame or upload',
      'Upload a cover',
      'Cover 1',
    ]);
    present(<String>[
      ar.storyMenuLabel,
      ar.storyCloseLabel,
      ar.chatRequestAccept,
      ar.chatRequestDeclineAction,
      ar.chatRequestNote,
      ar.chatRequestDecline,
      ar.reelTrimStartLabel,
      ar.reelCoverLabel,
      ar.reelCoverHint,
      ar.reelCoverUpload,
      ar.reelCoverFrame(1),
    ]);
    semantics.dispose();
  });

  testWidgets('reel overlay controls in Arabic', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      ReelPlayer(
        video: const ColoredBox(color: Color(0xFF8E9AB5)),
        authorName: 'Atelier Ifeoma',
        authorImage: null,
        caption: 'Walking the look',
        audioLabel: 'Original audio',
        likeCount: '18.4k',
        liked: true,
        saved: true,
        progress: 0.4,
        onLike: () {},
        onRepost: () {},
        onSave: () {},
        onFollow: () {},
        onToggleSound: () {},
      ),
    );
    gone(<String>['Unlike', 'Remove from saved', 'Repost', 'Follow']);
    present(<String>[
      ar.reelsUnlike,
      ar.reelsUnsave,
      ar.reelsRepost,
      ar.reelsFollow,
    ]);
    expect(find.bySemanticsLabel(RegExp('percent')), findsNothing);
    semantics.dispose();
  });
}
