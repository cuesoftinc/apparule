import 'dart:convert';

import 'package:apparule/src/features/feed/data/post_repository_api.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/reels/data/reel_repository_api.dart';
import 'package:apparule/src/features/reels/presentation/reel_comments_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';
import '../../../../helpers/recording_dio.dart';

/// A Reel the sample world does not have: the sheet reads, posts, likes and
/// replies through `GET|POST /posts/{id}/comments` and
/// `POST|DELETE /comments/{id}/like`, as the API serves a Reel.
const String _reelId = 'reel-0b7e';

Map<String, Object?> _comment(
  String id,
  String username,
  String body, {
  String? parentId,
  int likes = 0,
  bool liked = false,
}) => <String, Object?>{
  'id': id,
  'post_id': _reelId,
  'parent_id': parentId,
  'author': <String, Object?>{
    'id': 'acc-$username',
    'username': username,
    'avatar_url': null,
  },
  'body': body,
  'like_count': likes,
  'liked': liked,
  'hidden_by_moderation': false,
  'created_at': '2026-12-05T08:00:00Z',
};

Map<String, Object?> get _reel => <String, Object?>{
  'id': _reelId,
  'kind': 'reel',
  'designer': <String, Object?>{
    'id': 'acc-ada.studio',
    'username': 'ada.studio',
    'display_name': 'Ada Studio',
    'avatar_url': null,
    'is_designer': true,
  },
  'caption': 'Fitting day',
  'duration_ms': 8000,
  'playback': <String, Object?>{'state': 'ready'},
  'created_at': '2026-12-05T07:00:00Z',
};

class _Api {
  _Api() {
    rig = RecordingDio(_reply);
  }

  late final RecordingDio rig;
  var _next = 0;

  ResponseBody _reply(RequestOptions o, String body) {
    final path = o.path;
    if (path == '/api/v1/posts/$_reelId/comments' && o.method == 'GET') {
      return jsonReply(200, <String, Object?>{
        'items': <Object?>[
          _comment('c1', 'ngozi.wears', 'That drape is perfect', likes: 2),
          _comment('c2', 'ada.studio', 'Thank you, it is silk crepe'),
        ],
        'next_cursor': null,
      });
    }
    if (path == '/api/v1/posts/$_reelId/comments' && o.method == 'POST') {
      final sent = jsonDecode(body) as Map<String, dynamic>;
      return jsonReply(
        201,
        _comment(
          'new-${++_next}',
          'kofi.style',
          sent['body'] as String,
          parentId: sent['parent_id'] as String?,
        ),
      );
    }
    if (path == '/api/v1/comments/c1/like') {
      final on = o.method == 'POST';
      return jsonReply(
        200,
        _comment(
          'c1',
          'ngozi.wears',
          'That drape is perfect',
          likes: on ? 3 : 2,
          liked: on,
        ),
      );
    }
    if (path == '/api/v1/posts/$_reelId') return jsonReply(200, _reel);
    return jsonReply(404, <String, Object?>{
      'error': <String, Object?>{'code': 'not_found', 'message': path},
    });
  }

  List<({RequestOptions options, String body})> writes() =>
      <({RequestOptions options, String body})>[
        for (final r in rig.requests)
          if (r.options.method != 'GET') r,
      ];
}

Future<_Api> _pump(WidgetTester tester, {VoidCallback? onCommented}) async {
  final api = _Api();
  await tester.pumpApp(
    Scaffold(
      body: ReelCommentsSheet(
        reelId: _reelId,
        now: DateTime.utc(2026, 12, 5, 9),
        panel: true,
        onCommented: onCommented,
      ),
    ),
    postRepository: PostRepositoryApi(
      dio: api.rig.dio,
      fallback: PostRepositoryFake(),
    ),
    reelRepository: ReelRepositoryApi(dio: api.rig.dio),
  );
  await tester.pumpAndSettle();
  return api;
}

Finder _field() => find.descendant(
  of: find.byType(ReelCommentsSheet),
  matching: find.byType(EditableText),
);

void main() {
  testWidgets('a Reel the sample world lacks reads its comments', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('That drape is perfect', findRichText: true), findsOne);
    expect(
      find.text('Thank you, it is silk crepe', findRichText: true),
      findsOne,
    );
    expect(find.text('Couldn’t load comments'), findsNothing);
    // The Reel's designer answers with the Author tag.
    expect(find.text('Author'), findsOne);
  });

  testWidgets('Send posts the comment and shows the row the API returned', (
    tester,
  ) async {
    var commented = 0;
    final api = await _pump(tester, onCommented: () => commented++);
    await tester.enterText(_field(), 'Where can I order this?');
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();
    final post = api.writes().single;
    expect(post.options.path, '/api/v1/posts/$_reelId/comments');
    expect(jsonDecode(post.body), <String, Object?>{
      'body': 'Where can I order this?',
    });
    expect(
      find.text('Where can I order this?', findRichText: true),
      findsOne,
    );
    expect(find.text('kofi.style'), findsOne);
    expect(tester.widget<EditableText>(_field()).controller.text, isEmpty);
    expect(commented, 1);
  });

  testWidgets('the heart likes the comment on the server', (tester) async {
    final api = await _pump(tester);
    await tester.tap(find.bySemanticsLabel('Like comment').first);
    await tester.pumpAndSettle();
    final like = api.writes().single;
    expect(like.options.method, 'POST');
    expect(like.options.path, '/api/v1/comments/c1/like');
    expect(find.bySemanticsLabel('Unlike comment'), findsOne);
    expect(find.text('3'), findsOne);
  });

  testWidgets('Reply posts under the comment it answers', (tester) async {
    final api = await _pump(tester);
    await tester.tap(find.bySemanticsLabel('Reply to ngozi.wears'));
    await tester.pumpAndSettle();
    expect(find.text('Replying to @ngozi.wears'), findsOne);
    expect(
      tester.widget<EditableText>(_field()).controller.text,
      '@ngozi.wears ',
    );
    await tester.enterText(_field(), '@ngozi.wears same here');
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();
    final post = api.writes().single;
    expect(jsonDecode(post.body), <String, Object?>{
      'body': '@ngozi.wears same here',
      'parent_id': 'c1',
    });
    expect(find.text('Replying to @ngozi.wears'), findsNothing);
  });
}
