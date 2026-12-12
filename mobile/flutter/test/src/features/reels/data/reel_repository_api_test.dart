import 'dart:convert';
import 'dart:io';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/data/reel_repository_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

Map<String, Object?> _reel(
  String id, {
  bool liked = false,
  bool saved = false,
  bool reposted = false,
  int likes = 4,
  int saves = 0,
  int shares = 0,
  bool ready = true,
}) => {
  'id': id,
  'kind': 'reel',
  'designer': {
    'id': 'id-maison',
    'username': 'maisonadaora',
    'display_name': 'Maison Adaora',
    'avatar_url': 'https://cdn.example.com/maison.jpg',
    'is_designer': true,
    'verified': true,
  },
  'caption': 'Last look',
  'price': {'amount_minor': 245000000, 'currency': 'NGN'},
  'duration_ms': 5000,
  'playback': ready
      ? {
          'state': 'ready',
          'manifest_url': 'https://cdn.example.com/$id/master.m3u8',
          'poster_url': 'https://cdn.example.com/$id/poster.jpg',
        }
      : {'state': 'processing'},
  'like_count': likes,
  'comment_count': 2,
  'repost_count': 1,
  'save_count': saves,
  'share_count': shares,
  'view_count': 90,
  'liked': liked,
  'saved': saved,
  'reposted': reposted,
  'created_at': '2026-12-05T08:00:00Z',
};

void main() {
  test('For You and Following read their own routes', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(200, {
        'items': [_reel('r1')],
        'next_cursor': null,
      }),
    );
    final repo = ReelRepositoryApi(dio: rig.dio);
    final forYou = (await repo.reelsPage()).items;
    await repo.reelsPage(following: true);
    expect(rig.requests.map((r) => r.options.path), <String>[
      '/api/v1/reels',
      '/api/v1/reels/following',
    ]);
    final reel = forYou.single;
    expect(reel.designer, 'maisonadaora');
    expect(reel.posterAsset, 'https://cdn.example.com/r1/poster.jpg');
    expect(reel.videoAsset, 'https://cdn.example.com/r1/master.m3u8');
    expect(reel.likes, 4);
    expect(reel.reposts, 1);
    expect(reel.views, 90);
    expect(reel.lookLabel, '₦2,450,000');
  });

  test(
    'the rail counts come from the API: saves and shares included',
    () async {
      final rig = RecordingDio(
        (o, _) => jsonReply(200, _reel('r1', saves: 7, shares: 3)),
      );
      final reel = await ReelRepositoryApi(dio: rig.dio).reel('r1');
      expect(reel.likes, 4);
      expect(reel.comments, 2);
      expect(reel.reposts, 1);
      expect(reel.saves, 7);
      expect(reel.shares, 3);
    },
  );

  test('a payload without the counters reads zero', () async {
    final json = _reel('r1')
      ..remove('save_count')
      ..remove('share_count');
    final rig = RecordingDio((o, _) => jsonReply(200, json));
    final reel = await ReelRepositoryApi(dio: rig.dio).reel('r1');
    expect(reel.saves, 0);
    expect(reel.shares, 0);
  });

  test('saving reads the new save count back', () async {
    var saved = false;
    final rig = RecordingDio((o, _) {
      if (o.method == 'POST' && o.path.endsWith('/save')) {
        saved = true;
        return ResponseBody.fromString('', 204);
      }
      return jsonReply(200, _reel('r1', saved: saved, saves: saved ? 1 : 0));
    });
    final reel = await ReelRepositoryApi(dio: rig.dio).setSaved('r1', on: true);
    expect(reel.saved, isTrue);
    expect(reel.saves, 1);
  });

  test('a share POSTs the share route and reads the new total', () async {
    var shares = 2;
    final rig = RecordingDio((o, _) {
      if (o.method == 'POST' && o.path.endsWith('/share')) {
        shares = 3;
        return jsonReply(200, {'share_count': 3});
      }
      return jsonReply(200, _reel('r1', shares: shares));
    });
    final reel = await ReelRepositoryApi(dio: rig.dio).countShare('r1');
    expect(reel.shares, 3);
    expect(
      rig.requests.any(
        (r) =>
            r.options.method == 'POST' &&
            r.options.path == '/api/v1/posts/r1/share',
      ),
      isTrue,
    );
  });

  test('a Reel still processing has no video yet', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(200, _reel('r2', ready: false)),
    );
    final reel = await ReelRepositoryApi(dio: rig.dio).reel('r2');
    expect(reel.videoAsset, isNull);
  });

  test('the feed shape (cents and currency) maps too', () async {
    final json = _reel('r3')
      ..remove('price')
      ..['base_price_cents'] = 8500
      ..['currency'] = 'GBP';
    final rig = RecordingDio((o, _) => jsonReply(200, json));
    final reel = await ReelRepositoryApi(dio: rig.dio).reel('r3');
    expect(reel.lookLabel, '£85');
    expect(reel.lookPostId, 'r3');
  });

  test('a price with no currency shows none, the look stays', () async {
    final json = _reel('r4')
      ..remove('price')
      ..['base_price_cents'] = 8500;
    final rig = RecordingDio((o, _) => jsonReply(200, json));
    final reel = await ReelRepositoryApi(dio: rig.dio).reel('r4');
    expect(reel.lookLabel, isNull);
    expect(reel.lookPostId, 'r4');
  });

  test('like turns on with a POST and reads the new count', () async {
    var liked = false;
    final rig = RecordingDio((o, _) {
      if (o.method == 'POST' && o.path.endsWith('/like')) {
        liked = true;
        return ResponseBody.fromString('', 204);
      }
      return jsonReply(200, _reel('r1', liked: liked, likes: liked ? 5 : 4));
    });
    final reel = await ReelRepositoryApi(dio: rig.dio).setLiked('r1', on: true);
    expect(reel.liked, isTrue);
    expect(reel.likes, 5);
    expect(
      rig.requests.any(
        (r) =>
            r.options.method == 'POST' &&
            r.options.path == '/api/v1/posts/r1/like',
      ),
      isTrue,
    );
  });

  test('like off sends a DELETE', () async {
    var liked = true;
    final rig = RecordingDio((o, _) {
      if (o.method == 'DELETE') {
        liked = false;
        return ResponseBody.fromString('', 204);
      }
      return jsonReply(200, _reel('r1', liked: liked));
    });
    final reel = await ReelRepositoryApi(
      dio: rig.dio,
    ).setLiked('r1', on: false);
    expect(reel.liked, isFalse);
    expect(rig.requests.any((r) => r.options.method == 'DELETE'), isTrue);
  });

  test('save and repost use their own post routes', () async {
    final rig = RecordingDio((o, _) {
      if (o.method == 'GET') return jsonReply(200, _reel('r1'));
      return ResponseBody.fromString('', 204);
    });
    final repo = ReelRepositoryApi(dio: rig.dio);
    await repo.setSaved('r1', on: true);
    await repo.setReposted('r1', on: true);
    final writes = rig.requests
        .where((r) => r.options.method != 'GET')
        .map((r) => r.options.path);
    expect(writes, <String>[
      '/api/v1/posts/r1/save',
      '/api/v1/posts/r1/repost',
    ]);
  });

  test('a Reel gone is a not-found', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(404, {
        'error': {
          'code': 'not_found',
          'message': 'gone',
          'details': <String, Object?>{},
        },
      }),
    );
    await expectLater(
      ReelRepositoryApi(dio: rig.dio).reel('r9'),
      throwsA(isA<StateError>()),
    );
  });

  test('a rate limit on liking surfaces as rate-limited', () async {
    final rig = RecordingDio((o, _) {
      if (o.method == 'GET') return jsonReply(200, _reel('r1'));
      return jsonReply(429, {
        'error': {
          'code': 'rate_limited',
          'message': 'slow',
          'details': <String, Object?>{},
        },
      });
    });
    await expectLater(
      ReelRepositoryApi(dio: rig.dio).setLiked('r1', on: true),
      throwsA(isA<RateLimitedError>()),
    );
  });

  test("a profile grid reads that account's Reels", () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(200, {
        'items': [_reel('r1'), _reel('r2')],
        'next_cursor': null,
      }),
    );
    final page = await ReelRepositoryApi(
      dio: rig.dio,
    ).viewsPage('maisonadaora');
    expect(page.items, hasLength(2));
    expect(
      rig.requests.single.options.path,
      '/api/v1/profiles/maisonadaora/reels',
    );
  });

  test(
    'posting a Reel uploads through a reel ticket then creates it',
    () async {
      final rig = RecordingDio((o, body) {
        if (o.path == '/api/v1/media/tickets') {
          return jsonReply(201, {
            'id': 'b1',
            'upload': {
              'ticket': 'v1.t',
              'url': 'https://uploads.example.com/api/v1/uploads',
              'fields': ['images'],
            },
          });
        }
        if (o.path == '/api/v1/media/batches/b1') {
          return jsonReply(200, {
            'status': 'ready',
            'items': [
              {'id': 'media-7'},
            ],
          });
        }
        return jsonReply(202, _reel('r-new', ready: false));
      });
      final uploads = RecordingDio((o, b) => jsonReply(202, {}));
      final file = File('${Directory.systemTemp.path}/reel_test.mp4')
        ..writeAsBytesSync(<int>[0, 1, 2]);
      addTearDown(file.deleteSync);
      final repo = ReelRepositoryApi(
        dio: rig.dio,
        uploader: MediaUploader(
          rig.dio,
          pollEvery: Duration.zero,
          uploadDio: uploads.dio,
        ),
      );
      final reel = await repo.post(
        posterAsset: file.path,
        duration: const Duration(seconds: 5),
        caption: 'New one',
      );
      expect(reel.id, 'r-new');
      expect(reel.videoAsset, isNull);
      final ticket = rig.requests.firstWhere(
        (r) => r.options.path == '/api/v1/media/tickets',
      );
      expect(ticket.body, contains('"kind":"reel"'));
      final create = rig.requests.last;
      expect(create.options.path, '/api/v1/posts');
      expect(create.body, contains('"kind":"reel"'));
      expect(create.body, contains('"media_id":"media-7"'));
      expect(uploads.requests.single.options.headers['Upload-Ticket'], 'v1.t');
    },
  );

  test('the tagged look gives the Reel its price and turnaround', () async {
    final rig = RecordingDio((o, body) {
      if (o.path == '/api/v1/media/tickets') {
        return jsonReply(201, {
          'id': 'b1',
          'upload': {'ticket': 'v1.t', 'url': 'https://u.example.com/x'},
        });
      }
      if (o.path.startsWith('/api/v1/media/batches/')) {
        return jsonReply(200, {
          'status': 'ready',
          'items': [
            {'id': 'media-5'},
          ],
        });
      }
      return jsonReply(202, _reel('r-look'));
    });
    final uploads = RecordingDio((o, b) => jsonReply(202, {}));
    final clip = File('${Directory.systemTemp.path}/reel_look.mp4')
      ..writeAsBytesSync(<int>[0, 0, 0, 20]);
    addTearDown(clip.deleteSync);
    final repo = ReelRepositoryApi(
      dio: rig.dio,
      uploader: MediaUploader(
        rig.dio,
        pollEvery: Duration.zero,
        uploadDio: uploads.dio,
      ),
    );
    await repo.post(
      videoPath: clip.path,
      duration: const Duration(seconds: 9),
      caption: 'Fitting day',
      look: Post(
        id: 'post-9',
        designer: const PostDesigner(
          id: 'd1',
          username: 'maisonadaora',
          displayName: 'Maison Adaora',
        ),
        caption: 'Corset gown',
        styleTags: const <String>[],
        media: const <PostMedia>[],
        likeCount: 0,
        commentCount: 0,
        createdAt: DateTime.utc(2026, 12),
        basePriceCents: 8500,
        currency: 'GBP',
        turnaroundDays: 21,
      ),
    );
    final create = rig.requests.last;
    expect(create.options.path, '/api/v1/posts');
    expect(jsonDecode(create.body), {
      'kind': 'reel',
      'caption': 'Fitting day',
      'media': [
        {'media_id': 'media-5', 'alt_text': 'Fitting day'},
      ],
      'price': {'amount_minor': 8500, 'currency': 'GBP'},
      'turnaround_days': 21,
    });
  });

  test('a Reel with no tagged look sends no price', () async {
    final rig = RecordingDio((o, body) {
      if (o.path == '/api/v1/media/tickets') {
        return jsonReply(201, {
          'id': 'b1',
          'upload': {'ticket': 'v1.t', 'url': 'https://u.example.com/x'},
        });
      }
      if (o.path.startsWith('/api/v1/media/batches/')) {
        return jsonReply(200, {
          'status': 'ready',
          'items': [
            {'id': 'media-6'},
          ],
        });
      }
      return jsonReply(202, _reel('r-plain'));
    });
    final uploads = RecordingDio((o, b) => jsonReply(202, {}));
    final clip = File('${Directory.systemTemp.path}/reel_plain.mp4')
      ..writeAsBytesSync(<int>[0, 0, 0, 20]);
    addTearDown(clip.deleteSync);
    await ReelRepositoryApi(
      dio: rig.dio,
      uploader: MediaUploader(
        rig.dio,
        pollEvery: Duration.zero,
        uploadDio: uploads.dio,
      ),
    ).post(
      videoPath: clip.path,
      duration: const Duration(seconds: 9),
      caption: 'Fitting day',
    );
    final sent = jsonDecode(rig.requests.last.body) as Map<String, dynamic>;
    expect(sent.containsKey('price'), isFalse);
    expect(sent.containsKey('turnaround_days'), isFalse);
  });

  test('a recorded clip goes up as the Reel, ahead of any still', () async {
    final rig = RecordingDio((o, body) {
      if (o.path == '/api/v1/media/tickets') {
        return jsonReply(201, {
          'id': 'b1',
          'upload': {'ticket': 'v1.t', 'url': 'https://u.example.com/x'},
        });
      }
      if (o.path.startsWith('/api/v1/media/batches/')) {
        return jsonReply(200, {
          'status': 'ready',
          'items': [
            {'id': 'media-9'},
          ],
        });
      }
      return jsonReply(202, _reel('r-clip'));
    });
    final uploads = RecordingDio((o, b) => jsonReply(202, {}));
    final clip = File('${Directory.systemTemp.path}/reel_clip.mov')
      ..writeAsBytesSync(<int>[0, 0, 0, 20]);
    addTearDown(clip.deleteSync);
    final stages = <ReelPostStage>[];
    final repo = ReelRepositoryApi(
      dio: rig.dio,
      uploader: MediaUploader(
        rig.dio,
        pollEvery: Duration.zero,
        uploadDio: uploads.dio,
      ),
    );
    await repo.post(
      videoPath: clip.path,
      posterAsset: '/no/such/still.jpg',
      duration: const Duration(seconds: 5),
      onStage: (stage, _) => stages.add(stage),
    );
    final sent = uploads.requests.single.options;
    expect(sent.headers['Upload-Ticket'], 'v1.t');
    expect(stages, contains(ReelPostStage.checking));
    expect(rig.requests.last.body, contains('"media_id":"media-9"'));
  });

  test('the kept part and the chosen cover go up with the clip', () async {
    final rig = RecordingDio((o, body) {
      if (o.path == '/api/v1/media/tickets') {
        return jsonReply(201, {
          'id': 'b1',
          'upload': {'ticket': 'v1.t', 'url': 'https://u.example.com/x'},
        });
      }
      if (o.path.startsWith('/api/v1/media/batches/')) {
        return jsonReply(200, {
          'status': 'ready',
          'items': [
            {'id': 'media-3'},
          ],
        });
      }
      return jsonReply(202, _reel('r-cut'));
    });
    final uploads = RecordingDio((o, b) => jsonReply(202, {}));
    final clip = File('${Directory.systemTemp.path}/reel_cut.mp4')
      ..writeAsBytesSync(<int>[0, 0, 0, 20]);
    final cover = File('${Directory.systemTemp.path}/reel_cover.jpg')
      ..writeAsBytesSync(<int>[1, 2, 3]);
    addTearDown(clip.deleteSync);
    addTearDown(cover.deleteSync);
    final repo = ReelRepositoryApi(
      dio: rig.dio,
      uploader: MediaUploader(
        rig.dio,
        pollEvery: Duration.zero,
        uploadDio: uploads.dio,
      ),
    );
    await repo.post(
      videoPath: clip.path,
      duration: const Duration(seconds: 9),
      choices: ClipChoices(
        start: const Duration(milliseconds: 2500),
        end: const Duration(seconds: 12),
        coverAt: const Duration(milliseconds: 3250),
        coverPath: cover.path,
      ),
    );
    final form = uploads.requests.single.options.data! as FormData;
    expect(
      <String, String>{for (final f in form.fields) f.key: f.value},
      {'trim_start': '2.500', 'trim_end': '12.000', 'cover_at': '3.250'},
    );
    expect(form.files.map((f) => f.key), <String>['images', 'cover']);
  });

  test('a clip with no choices sends no text parts and no cover', () async {
    final rig = RecordingDio((o, body) {
      if (o.path == '/api/v1/media/tickets') {
        return jsonReply(201, {
          'id': 'b1',
          'upload': {'ticket': 'v1.t', 'url': 'https://u.example.com/x'},
        });
      }
      if (o.path.startsWith('/api/v1/media/batches/')) {
        return jsonReply(200, {
          'status': 'ready',
          'items': [
            {'id': 'media-4'},
          ],
        });
      }
      return jsonReply(202, _reel('r-whole'));
    });
    final uploads = RecordingDio((o, b) => jsonReply(202, {}));
    final clip = File('${Directory.systemTemp.path}/reel_whole.mp4')
      ..writeAsBytesSync(<int>[0, 0, 0, 20]);
    addTearDown(clip.deleteSync);
    final repo = ReelRepositoryApi(
      dio: rig.dio,
      uploader: MediaUploader(
        rig.dio,
        pollEvery: Duration.zero,
        uploadDio: uploads.dio,
      ),
    );
    await repo.post(videoPath: clip.path, duration: const Duration(seconds: 9));
    final form = uploads.requests.single.options.data! as FormData;
    expect(form.fields, isEmpty);
    expect(form.files.map((f) => f.key), <String>['images']);
  });

  test('a refused upload throws a refusal and creates nothing', () async {
    final rig = RecordingDio((o, body) {
      if (o.path == '/api/v1/media/tickets') {
        return jsonReply(201, {
          'id': 'b1',
          'upload': {'ticket': 't', 'url': 'https://u.example.com/x'},
        });
      }
      return jsonReply(200, {'status': 'refused', 'items': <Object?>[]});
    });
    final uploads = RecordingDio((o, b) => jsonReply(202, {}));
    final file = File('${Directory.systemTemp.path}/reel_refused.mp4')
      ..writeAsBytesSync(<int>[0]);
    addTearDown(file.deleteSync);
    final repo = ReelRepositoryApi(
      dio: rig.dio,
      uploader: MediaUploader(
        rig.dio,
        pollEvery: Duration.zero,
        uploadDio: uploads.dio,
      ),
    );
    await expectLater(
      repo.post(posterAsset: file.path, duration: const Duration(seconds: 5)),
      throwsA(isA<ApiFailure>()),
    );
    expect(rig.requests.any((r) => r.options.path == '/api/v1/posts'), isFalse);
  });
}
