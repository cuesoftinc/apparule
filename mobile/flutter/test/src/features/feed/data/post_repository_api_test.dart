import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/feed/data/post_repository_api.dart';
import 'package:apparule/src/features/feed/domain/media_refusal.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/tag_suggestion.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

// The post calls tested at the repository seam: a recording Dio adapter
// serves canned `/api/v1` JSON, no platform channels.

class _Adapter implements HttpClientAdapter {
  _Adapter(this._reply);

  final ResponseBody Function(RequestOptions options, String body) _reply;
  final List<({RequestOptions options, String body})> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = <int>[
      if (requestStream != null)
        for (final chunk in await requestStream.toList()) ...chunk,
    ];
    final body = utf8.decode(bytes);
    requests.add((options: options, body: body));
    return _reply(options, body);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

ResponseBody _empty() => ResponseBody.fromString('', 204);

Map<String, Object?> _post({bool liked = false, bool saved = false}) => {
  'id': 'post-1',
  'designer': {
    'id': 'des-1',
    'username': 'maisonadaora',
    'display_name': 'Maison Adaora',
    'avatar_url': null,
    'verified': true,
  },
  'caption': 'Agbada set',
  'style_tags': ['runway'],
  'base_price_cents': 4500000,
  'currency': 'NGN',
  'turnaround_days': 14,
  'media': [
    {'id': 'm1', 'url': 'https://cdn.example.com/a.jpg', 'alt_text': 'Agbada'},
  ],
  'like_count': liked ? 5 : 4,
  'comment_count': 2,
  'save_count': saved ? 3 : 2,
  'share_count': 6,
  'liked': liked,
  'saved': saved,
  'created_at': '2026-11-01T10:00:00Z',
};

void main() {
  late _Adapter adapter;
  late PostRepositoryApi repository;

  void arrange(ResponseBody Function(RequestOptions, String) reply) {
    adapter = _Adapter(reply);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
      ..httpClientAdapter = adapter;
    // The upload service shares the recording adapter; polls never wait.
    repository = PostRepositoryApi(
      dio: dio,
      uploader: MediaUploader(dio, pollEvery: Duration.zero, uploadDio: dio),
    );
  }

  test(
    'Not Interested posts, and Undo deletes, /posts/{id}/not-interested',
    () async {
      arrange((_, _) => _empty());

      await repository.setNotInterested('post-1', on: true);
      await repository.setNotInterested('post-1', on: false);

      expect(
        adapter.requests.map((r) => '${r.options.method} ${r.options.path}'),
        <String>[
          'POST /api/v1/posts/post-1/not-interested',
          'DELETE /api/v1/posts/post-1/not-interested',
        ],
      );
    },
  );

  test('homeFeed reads GET /feed and maps the post JSON', () async {
    arrange(
      (_, _) => _json(200, {
        'items': [_post()],
        'next_cursor': null,
      }),
    );

    final posts = await repository.homeFeed();

    expect(adapter.requests.single.options.path, '/api/v1/feed');
    expect(posts.single.id, 'post-1');
    expect(posts.single.designer.verified, isTrue);
    expect(posts.single.basePriceCents, 4500000);
    expect(posts.single.media.single.altText, 'Agbada');
  });

  test('a post reads its price in the currency the server names, and '
      'without one shows no price (no currency is assumed)', () async {
    arrange(
      (_, _) => _json(200, {
        'items': [
          {..._post(), 'id': 'priced', 'currency': 'GBP'},
          {..._post(), 'id': 'unnamed'}..remove('currency'),
        ],
        'next_cursor': null,
      }),
    );

    final posts = await repository.homeFeed();

    expect(posts.first.currency, 'GBP');
    expect(posts.first.basePriceCents, 4500000);
    expect(posts.last.basePriceCents, isNull);
    expect(posts.last.currency, isEmpty);
  });

  test('a paged list follows next_cursor to the last page', () async {
    arrange((options, _) {
      final cursor = options.queryParameters['cursor'];
      return _json(200, {
        'items': [_post()],
        'next_cursor': cursor == null ? 'c2' : null,
      });
    });

    final posts = await repository.homeFeed();

    expect(posts, hasLength(2));
    expect(adapter.requests, hasLength(2));
    expect(adapter.requests.last.options.queryParameters['cursor'], 'c2');
  });

  test('explorePage sends the tag, near_me and one page at a time', () async {
    arrange(
      (_, _) => _json(200, {
        'items': [_post()],
        'next_cursor': 'c2',
      }),
    );

    final page = await repository.explorePage(
      query: ' agbada ',
      tag: 'runway',
      nearMe: true,
      cursor: 'c1',
    );

    final explore = adapter.requests.single.options;
    expect(explore.path, '/api/v1/explore');
    expect(explore.queryParameters['q'], 'agbada');
    expect(explore.queryParameters['tags'], 'runway');
    expect(explore.queryParameters['near_me'], '1');
    expect(explore.queryParameters['cursor'], 'c1');
    expect(explore.queryParameters['limit'], 20);
    expect(page.items, hasLength(1));
    expect(page.nextCursor, 'c2');
  });

  test('designersPage reads the designer search a page at a time', () async {
    arrange(
      (_, _) => _json(200, {
        'items': [
          {
            'username': 'maisonadaora',
            'display_name': 'Maison Adaora',
            'avatar_url': null,
            'verified': true,
            'is_designer': true,
            'meta': 'Lagos, Nigeria',
            'viewer_follows': true,
          },
        ],
        'next_cursor': 'c2',
      }),
    );

    final page = await repository.designersPage(' agbada ');

    final request = adapter.requests.single.options;
    expect(request.path, '/api/v1/designers');
    expect(request.queryParameters['q'], 'agbada');
    expect(page.items.single.locality, 'Lagos, Nigeria');
    expect(page.items.single.viewerFollows, isTrue);
    expect(page.nextCursor, 'c2');
  });

  test('explorePage sends the category the server filters by, and no other '
      'category value without one', () async {
    arrange((_, _) => _json(200, {'items': <Object?>[], 'next_cursor': null}));

    await repository.explorePage(category: 'men');
    expect(adapter.requests.last.options.queryParameters['category'], 'men');

    await repository.explorePage();
    expect(
      adapter.requests.last.options.queryParameters.containsKey('category'),
      isFalse,
    );
    expect(
      adapter.requests.last.options.queryParameters.containsKey('cursor'),
      isFalse,
    );
  });

  test('setLiked on POSTs a like, then rereads the post', () async {
    var liked = false;
    arrange((options, _) {
      if (options.method == 'POST' && options.path.endsWith('/like')) {
        liked = true;
        return _empty();
      }
      return _json(200, _post(liked: liked));
    });

    final updated = await repository.setLiked('post-1', on: true);

    expect(
      adapter.requests.map((r) => '${r.options.method} ${r.options.path}'),
      <String>['POST /api/v1/posts/post-1/like', 'GET /api/v1/posts/post-1'],
    );
    expect(updated.liked, isTrue);
    expect(updated.likeCount, 5);
  });

  test('setSaved off DELETEs the save', () async {
    arrange((options, _) {
      if (options.method == 'DELETE') return _empty();
      return _json(
        200,
        _post(saved: options.method == 'GET' && adapter.requests.length == 1),
      );
    });

    await repository.setSaved('post-1', on: false);

    expect(adapter.requests[0].options.method, 'DELETE');
    expect(adapter.requests[0].options.path, '/api/v1/posts/post-1/save');
  });

  test('a post carries its save and share counts', () async {
    arrange((_, _) => _json(200, _post(saved: true)));

    final post = await repository.post('post-1');

    expect(post.saveCount, 3);
    expect(post.shareCount, 6);
    expect(post.saved, isTrue);
  });

  test('setSaved on reads the new save count back', () async {
    arrange((options, _) {
      if (options.method == 'POST') return _empty();
      return _json(200, _post(saved: adapter.requests.length > 1));
    });

    final updated = await repository.setSaved('post-1', on: true);

    expect(updated.saved, isTrue);
    expect(updated.saveCount, 3);
  });

  test('setFollow POSTs and DELETEs /follows/{designer}', () async {
    arrange((_, _) => _empty());

    await repository.setFollow('maisonadaora', follow: true);
    await repository.setFollow('maisonadaora', follow: false);

    expect(
      adapter.requests.map((r) => '${r.options.method} ${r.options.path}'),
      <String>[
        'POST /api/v1/follows/maisonadaora',
        'DELETE /api/v1/follows/maisonadaora',
      ],
    );
  });

  test('comments hides moderated ones; addComment posts the body', () async {
    Map<String, Object?> comment(String id, {bool hidden = false}) => {
      'id': id,
      'post_id': 'post-1',
      'author': {'id': 'u1', 'username': 'temi', 'avatar_url': null},
      'body': 'Lovely',
      'like_count': 1,
      'liked': false,
      'hidden_by_moderation': hidden,
      'created_at': '2026-11-02T10:00:00Z',
    };
    arrange((options, _) {
      if (options.method == 'POST') return _json(201, comment('c3'));
      return _json(200, {
        'items': [comment('c1'), comment('c2', hidden: true)],
        'next_cursor': null,
      });
    });

    final list = (await repository.commentsPage('post-1')).items;
    final added = await repository.addComment('post-1', 'Thanks');

    expect(list.map((c) => c.id), ['c1']);
    expect(added.id, 'c3');
    expect(jsonDecode(adapter.requests.last.body), {'body': 'Thanks'});
  });

  test('addComment sends its client key so a retry posts once', () async {
    arrange(
      (options, _) => _json(201, {
        'id': 'c3',
        'post_id': 'post-1',
        'author': {'id': 'u1', 'username': 'temi', 'avatar_url': null},
        'body': 'Thanks',
        'like_count': 0,
        'liked': false,
        'created_at': '2026-11-02T10:00:00Z',
      }),
    );

    await repository.addComment('post-1', 'Thanks', clientKey: 'send-1');
    await repository.addComment('post-1', 'Thanks');

    expect(adapter.requests.first.options.headers['Idempotency-Key'], 'send-1');
    expect(
      adapter.requests.last.options.headers.containsKey('Idempotency-Key'),
      isFalse,
    );
  });

  test('setLiked and setCommentLiked send the wanted state only', () async {
    arrange((options, _) {
      if (options.path.contains('/comments/')) {
        return _json(200, {
          'id': 'c1',
          'post_id': 'post-1',
          'author': {'id': 'u1', 'username': 'temi', 'avatar_url': null},
          'body': 'Lovely',
          'like_count': 0,
          'liked': false,
          'created_at': '2026-11-02T10:00:00Z',
        });
      }
      return options.method == 'GET' ? _json(200, _post()) : _empty();
    });

    await repository.setCommentLiked('c1', on: false);
    await repository.setCommentLiked('c1', on: true);
    await repository.setLiked('post-1', on: false);

    expect(
      adapter.requests
          .where((r) => r.options.method != 'GET')
          .map((r) => '${r.options.method} ${r.options.path}'),
      <String>[
        'DELETE /api/v1/comments/c1/like',
        'POST /api/v1/comments/c1/like',
        'DELETE /api/v1/posts/post-1/like',
      ],
    );
  });

  test('comment authors carry the press and buyer badges', () async {
    Map<String, Object?> comment(String id, Map<String, Object?> author) => {
      'id': id,
      'post_id': 'post-1',
      'author': {'id': 'u1', 'username': 'temi', ...author},
      'body': 'Lovely',
      'like_count': 0,
      'liked': false,
      'created_at': '2026-11-02T10:00:00Z',
    };
    arrange(
      (_, _) => _json(200, {
        'items': [
          comment('c1', {'press_verified': true}),
          comment('c2', {'buyer_verified': true}),
          comment('c3', {}),
        ],
        'next_cursor': null,
      }),
    );

    final list = (await repository.commentsPage('post-1')).items;

    expect(list.map((c) => c.author.pressVerified), [true, false, false]);
    expect(list.map((c) => c.author.buyerVerified), [false, true, false]);
  });

  test('a profile account carries the press and buyer badges', () async {
    arrange(
      (_, _) => _json(200, {
        'kind': 'account',
        'viewer_is_self': false,
        'account': {
          'username': 'chloe.mr',
          'display_name': 'Chloe',
          'press_verified': true,
          'buyer_verified': true,
        },
      }),
    );

    final profile = await repository.publicProfile('chloe.mr');

    expect(profile.pressVerified, isTrue);
    expect(profile.buyerVerified, isTrue);
  });

  test('the saved, posts and postsBy reads use their own endpoints', () async {
    arrange(
      (_, _) => _json(200, {
        'items': [_post()],
        'next_cursor': null,
      }),
    );

    await repository.savedPostsPage();
    await repository.postsPage('maisonadaora');
    await repository.postsBy('maisonadaora');

    expect(adapter.requests.map((r) => r.options.path), <String>[
      '/api/v1/me/saved',
      '/api/v1/profiles/maisonadaora/posts',
      '/api/v1/profiles/maisonadaora/posts',
    ]);
    expect(adapter.requests[0].options.queryParameters['limit'], 20);
    expect(adapter.requests[2].options.queryParameters['limit'], 100);
  });

  test(
    'repostsPage reads the reposts endpoint and keeps Reels as Reels',
    () async {
      arrange(
        (_, _) => _json(200, {
          'items': [
            {..._post(), 'kind': 'image'},
            {..._post(), 'id': 'reel-1', 'kind': 'reel'},
            {..._post(), 'id': 'replay-1', 'kind': 'replay'},
          ],
          'next_cursor': null,
        }),
      );

      final page = await repository.repostsPage('maisonadaora');

      expect(
        adapter.requests.single.options.path,
        '/api/v1/profiles/maisonadaora/reposts',
      );
      expect(page.items.map((p) => (p.id, p.reel)), <(String, bool)>[
        ('post-1', false),
        ('reel-1', true),
        ('replay-1', true),
      ]);
    },
  );

  // GET /posts/{id} answers a Reel's own shape for a Reel or a replay (api
  // model `Reel`): no media, base_price_cents, currency or turnaround_days,
  // style_tags may be null and the price is money. Read as a post it keeps
  // its poster and price and says it is a Reel, so every caller (Post
  // Detail, the Look Sheet, a shared look, Request) opens or draws it.
  for (final kind in <String>['reel', 'replay']) {
    test('a $kind read through GET /posts/{id} is a Reel post', () async {
      arrange(
        (_, _) => _json(200, {
          'id': 'reel-9',
          'kind': kind,
          'designer': {
            'id': 'des-1',
            'username': 'maisonadaora',
            'display_name': 'Maison Adaora',
            'avatar_url': null,
            'is_designer': true,
            'verified': true,
          },
          'caption': 'Runway walk',
          'style_tags': null,
          'price': {'amount_minor': 8500, 'currency': 'GBP'},
          'duration_ms': 9000,
          'playback': {
            'state': 'ready',
            'manifest_url': 'https://cdn.example.com/r.m3u8',
            'poster_url': 'https://cdn.example.com/r.jpg',
          },
          'like_count': 7,
          'comment_count': 1,
          'repost_count': 0,
          'save_count': 2,
          'share_count': 0,
          'view_count': 40,
          'liked': true,
          'saved': false,
          'reposted': false,
          'try_on_ready': false,
          'created_at': '2026-12-01T10:00:00Z',
        }),
      );

      final post = await repository.post('reel-9');

      expect(adapter.requests.single.options.path, '/api/v1/posts/reel-9');
      expect(post.reel, isTrue);
      expect(post.styleTags, isEmpty);
      expect(post.media.single.url, 'https://cdn.example.com/r.jpg');
      expect(post.basePriceCents, 8500);
      expect(post.currency, 'GBP');
      expect(post.turnaroundDays, 0);
      expect(post.likeCount, 7);
      expect(post.liked, isTrue);
    });
  }

  test('a look read through GET /posts/{id} is not a Reel', () async {
    arrange((_, _) => _json(200, {..._post(), 'kind': 'image'}));

    final post = await repository.post('post-1');

    expect(post.reel, isFalse);
    expect(post.media.single.url, 'https://cdn.example.com/a.jpg');
    expect(post.basePriceCents, 4500000);
  });

  test('taggedPage reads the tagged endpoint', () async {
    arrange(
      (_, _) => _json(200, {
        'items': [
          {..._post(), 'id': 'post-7', 'kind': 'image'},
          {..._post(), 'id': 'reel-2', 'kind': 'reel'},
        ],
        'next_cursor': null,
      }),
    );

    final page = await repository.taggedPage('ibukun');

    expect(
      adapter.requests.single.options.path,
      '/api/v1/profiles/ibukun/tagged',
    );
    expect(page.items.map((p) => (p.id, p.reel)), <(String, bool)>[
      ('post-7', false),
      ('reel-2', true),
    ]);
  });

  test('setGarmentLength PATCHes the post with garment_length_cm and reads '
      'the post back', () async {
    arrange(
      (options, _) => _json(200, {
        ..._post(),
        'id': 'post-new',
        'garment_length_cm': 138.5,
        'garment_length_wanted': false,
        'front_photo_wanted': true,
      }),
    );

    final post = await repository.setGarmentLength('post-new', 138.5);

    final sent = adapter.requests.last;
    expect(sent.options.method, 'PATCH');
    expect(sent.options.path, '/api/v1/posts/post-new');
    expect(jsonDecode(sent.body), {'garment_length_cm': 138.5});
    expect(post.garmentLengthCm, 138.5);
    expect(post.garmentLengthWanted, isFalse);
    expect(post.frontPhotoWanted, isTrue);
  });

  group('createPost (C15)', () {
    late List<PostMedia> media;

    setUp(() {
      final dir = Directory.systemTemp.createTempSync('composer');
      addTearDown(() => dir.deleteSync(recursive: true));
      media = <PostMedia>[
        for (final name in <String>['front.jpg', 'back.png'])
          PostMedia(
            url: (File('${dir.path}/$name')..writeAsStringSync(name)).path,
            altText: 'Outfit by Maison Adaora',
          ),
      ];
    });

    const uploadUrl = 'https://uploads.example.com/api/v1/uploads';

    ResponseBody ticket() => _json(201, {
      'id': 'batch-1',
      'kind': 'post_media',
      'status': 'awaiting_upload',
      'items': <Object?>[],
      'upload': {
        'ticket': 'v1.ticket',
        'url': uploadUrl,
        'fields': ['images'],
        'max_files': 2,
      },
    });

    test('uploads every photo in one batch, then POSTs /posts with the ready '
        'media ids in order', () async {
      var polls = 0;
      arrange((options, _) {
        switch (options.path) {
          case '/api/v1/media/tickets':
            return ticket();
          case uploadUrl:
            return _json(202, {'batch_id': 'batch-1', 'status': 'stored'});
          case '/api/v1/media/batches/batch-1':
            polls++;
            return _json(200, {
              'id': 'batch-1',
              'status': polls == 1 ? 'awaiting_upload' : 'ready',
              'items': polls == 1
                  ? <Object?>[]
                  : [
                      {'id': 'm-front', 'url': 'https://cdn/x', 'width': 1},
                      {'id': 'm-back', 'url': 'https://cdn/y', 'width': 1},
                    ],
            });
          case '/api/v1/posts':
            return _json(201, {..._post(), 'id': 'post-new'});
        }
        return _json(404, {'error': 'not_found'});
      });

      final post = await repository.createPost(
        caption: 'Fresh agbada drop',
        media: media,
        snapshotSessionId: 'ms-latest',
      );

      expect(adapter.requests.map((r) => r.options.path), <String>[
        '/api/v1/media/tickets',
        uploadUrl,
        '/api/v1/media/batches/batch-1',
        '/api/v1/media/batches/batch-1',
        '/api/v1/posts',
      ]);
      expect(jsonDecode(adapter.requests.first.body), {
        'kind': 'post',
        'count': 2,
      });
      final upload = adapter.requests[1].options;
      expect(upload.headers['Upload-Ticket'], 'v1.ticket');
      final form = upload.data! as FormData;
      expect(form.files.map((f) => f.key), <String>['images', 'images']);
      expect(form.files.map((f) => f.value.filename), <String>[
        'front.jpg',
        'back.png',
      ]);
      // Field by field: the composer passed a snapshot (D95), so it goes out.
      expect(jsonDecode(adapter.requests.last.body), {
        'caption': 'Fresh agbada drop',
        'snapshot_session_id': 'ms-latest',
        'media': [
          {'media_id': 'm-front', 'alt_text': 'Outfit by Maison Adaora'},
          {'media_id': 'm-back', 'alt_text': 'Outfit by Maison Adaora'},
        ],
      });
      expect(post.id, 'post-new');
    });

    test('a post without a snapshot sends no snapshot_session_id', () async {
      arrange((options, _) {
        switch (options.path) {
          case '/api/v1/media/tickets':
            return ticket();
          case uploadUrl:
            return _json(202, {'batch_id': 'batch-1', 'status': 'stored'});
          case '/api/v1/media/batches/batch-1':
            return _json(200, {
              'id': 'batch-1',
              'status': 'ready',
              'items': [
                {'id': 'm-front', 'url': 'https://cdn/x', 'width': 1},
                {'id': 'm-back', 'url': 'https://cdn/y', 'width': 1},
              ],
            });
          case '/api/v1/posts':
            return _json(201, {..._post(), 'id': 'post-new'});
        }
        return _json(404, {'error': 'not_found'});
      });

      await repository.createPost(caption: 'No fit data', media: media);

      final body =
          jsonDecode(adapter.requests.last.body) as Map<String, dynamic>;
      expect(adapter.requests.last.options.path, '/api/v1/posts');
      expect(body.containsKey('snapshot_session_id'), isFalse);
      expect(body['caption'], 'No fit data');
    });

    test(
      "the gate's 422 is the refusal it names; nothing is published",
      () async {
        arrange((options, _) {
          switch (options.path) {
            case '/api/v1/media/tickets':
              return ticket();
            case uploadUrl:
              return _json(422, {
                'error': {
                  'code': 'refused_unsure',
                  'message': "We couldn't tell what this photo shows.",
                  'details': {
                    'outcome': 'refused_unsure',
                    'index': 1,
                    'decision_id': 'dec-1',
                    'appeal_token': 'tok-1',
                  },
                },
              });
          }
          return _json(404, {'error': 'not_found'});
        });

        await expectLater(
          repository.createPost(caption: 'x', media: media),
          throwsA(
            isA<MediaRefusedException>()
                .having((e) => e.index, 'index', 1)
                .having((e) => e.refusal.code, 'code', 'refused_unsure')
                .having(
                  (e) => e.refusal.message,
                  'message',
                  "We couldn't tell what this photo shows.",
                )
                .having((e) => e.refusal.appealToken, 'token', 'tok-1'),
          ),
        );
        expect(
          adapter.requests.map((r) => r.options.path),
          isNot(contains('/api/v1/posts')),
        );
      },
    );

    test('a refusal that names no photo carries no index', () async {
      arrange((options, _) {
        switch (options.path) {
          case '/api/v1/media/tickets':
            return ticket();
          case uploadUrl:
            return _json(422, {
              'error': {
                'code': 'refused_not_fashion',
                'message': 'This upload does not show fashion.',
                'details': {'outcome': 'refused_not_fashion'},
              },
            });
        }
        return _json(404, {'error': 'not_found'});
      });

      await expectLater(
        repository.createPost(caption: 'x', media: media),
        throwsA(
          isA<MediaRefusedException>()
              .having((e) => e.index, 'index', isNull)
              .having((e) => e.refusal.code, 'code', 'refused_not_fashion'),
        ),
      );
    });

    test('any other upload failure stays an API failure', () async {
      arrange((options, _) {
        if (options.path == '/api/v1/media/tickets') return ticket();
        // A queue outage, not the safety check starting (that is sent again).
        return _json(503, {
          'error': {
            'code': 'service_unavailable',
            'message': 'Uploads are temporarily unavailable',
            'details': {'reason': 'queue_unavailable'},
          },
        });
      });

      await expectLater(
        repository.createPost(caption: 'x', media: media),
        throwsA(
          isA<ApiFailure>()
              .having((e) => e.status, 'status', 503)
              .having((e) => e.code, 'code', 'service_unavailable'),
        ),
      );
      expect(adapter.requests, hasLength(2));
    });

    ResponseBody ready() => _json(200, {
      'id': 'batch-1',
      'status': 'ready',
      'items': [
        {'id': 'm-front', 'url': 'https://cdn/x', 'width': 1},
        {'id': 'm-back', 'url': 'https://cdn/y', 'width': 1},
      ],
    });

    ResponseBody suggestionServer(RequestOptions options) {
      switch (options.path) {
        case '/api/v1/media/tickets':
          return ticket();
        case uploadUrl:
          return _json(202, {'batch_id': 'batch-1', 'status': 'stored'});
        case '/api/v1/media/batches/batch-1':
          return ready();
        case '/api/v1/posts/tag-suggestions':
          return _json(200, {
            'audience': 'men',
            'tags': ['agbada', 'wedding'],
            'vocabulary': {
              'audience': ['women', 'men', 'unisex'],
              'garment': ['agbada', 'suit'],
              'occasion': ['wedding'],
              'fabric': ['lace'],
            },
          });
        case '/api/v1/posts':
          return _json(201, {..._post(), 'id': 'post-new'});
      }
      return _json(404, {'error': 'not_found'});
    }

    test('suggestTags uploads the photos, asks for suggestions with their '
        'media ids and the caption, and publish reuses the upload', () async {
      arrange((options, _) => suggestionServer(options));

      final suggestion = await repository.suggestTags(
        media: media,
        caption: '  Fresh agbada drop ',
      );

      expect(suggestion.audience, PostAudience.men);
      expect(suggestion.tags, <String>['agbada', 'wedding']);
      expect(suggestion.vocabulary.garment, <String>['agbada', 'suit']);
      expect(suggestion.vocabulary.fabric, <String>['lace']);
      final asked = adapter.requests.last;
      expect(asked.options.method, 'POST');
      expect(asked.options.path, '/api/v1/posts/tag-suggestions');
      expect(jsonDecode(asked.body), {
        'media': [
          {'media_id': 'm-front'},
          {'media_id': 'm-back'},
        ],
        'caption': 'Fresh agbada drop',
      });

      final sent = adapter.requests.length;
      await repository.createPost(
        caption: 'Fresh agbada drop',
        media: media,
        styleTags: const <String>['men', 'agbada'],
        garmentLengthCm: 142.5,
      );

      // No second ticket, upload or poll: the publish used the same ids.
      expect(adapter.requests.skip(sent).map((r) => r.options.path), <String>[
        '/api/v1/posts',
      ]);
      final body =
          jsonDecode(adapter.requests.last.body) as Map<String, dynamic>;
      expect(body['style_tags'], <String>['men', 'agbada']);
      expect(body['garment_length_cm'], 142.5);
      expect(body['media'], [
        {'media_id': 'm-front', 'alt_text': 'Outfit by Maison Adaora'},
        {'media_id': 'm-back', 'alt_text': 'Outfit by Maison Adaora'},
      ]);
    });

    test('a suggestion reads the first four photos only (the server takes '
        '1 to 4)', () async {
      final dir = Directory.systemTemp.createTempSync('composer5');
      addTearDown(() => dir.deleteSync(recursive: true));
      final five = <PostMedia>[
        for (var i = 0; i < 5; i++)
          PostMedia(
            url: (File('${dir.path}/p$i.jpg')..writeAsStringSync('$i')).path,
            altText: 'Outfit',
          ),
      ];
      arrange((options, _) {
        if (options.path == '/api/v1/media/batches/batch-1') {
          return _json(200, {
            'id': 'batch-1',
            'status': 'ready',
            'items': [
              for (var i = 0; i < 5; i++)
                {'id': 'm$i', 'url': 'https://cdn/$i', 'width': 1},
            ],
          });
        }
        return suggestionServer(options);
      });

      await repository.suggestTags(media: five, caption: 'x');

      final sent = jsonDecode(adapter.requests.last.body) as Map;
      expect(
        (sent['media'] as List).map((m) => (m as Map)['media_id']),
        <Object?>['m0', 'm1', 'm2', 'm3'],
      );
    });

    test('a suggestion with no model answer falls back to the standard '
        'vocabulary and sends no empty caption', () async {
      arrange((options, _) {
        if (options.path == '/api/v1/posts/tag-suggestions') {
          return _json(200, {'audience': null, 'tags': <Object?>[]});
        }
        return suggestionServer(options);
      });

      final suggestion = await repository.suggestTags(
        media: media,
        caption: '   ',
      );

      expect(suggestion.audience, isNull);
      expect(suggestion.tags, isEmpty);
      expect(suggestion.vocabulary, TagVocabulary.standard);
      expect(
        jsonDecode(adapter.requests.last.body),
        containsPair('media', hasLength(2)),
      );
      expect(
        (jsonDecode(adapter.requests.last.body) as Map).containsKey('caption'),
        isFalse,
      );
    });

    test('a failed suggestion throws, and the publish still uploads once '
        'and sends no style_tags without any', () async {
      arrange((options, _) {
        if (options.path == '/api/v1/posts/tag-suggestions') {
          return _json(429, {
            'error': {'code': 'rate_limited', 'message': 'Slow down'},
          });
        }
        return suggestionServer(options);
      });

      await expectLater(
        repository.suggestTags(media: media, caption: 'x'),
        throwsA(isA<RateLimitedError>()),
      );
      await repository.createPost(caption: 'x', media: media);

      final tickets = adapter.requests.where(
        (r) => r.options.path == '/api/v1/media/tickets',
      );
      expect(tickets, hasLength(1));
      final body =
          jsonDecode(adapter.requests.last.body) as Map<String, dynamic>;
      expect(body.containsKey('style_tags'), isFalse);
    });

    test('a photo refused during the suggestion is uploaded again at '
        'publish, so its refusal still reaches the screen', () async {
      var uploads = 0;
      arrange((options, _) {
        if (options.path == uploadUrl) {
          uploads++;
          return _json(422, {
            'error': {
              'code': 'refused_unsure',
              'message': 'Not sure',
              'details': {'index': 0, 'appeal_token': 'tok-1'},
            },
          });
        }
        return suggestionServer(options);
      });

      await expectLater(
        repository.suggestTags(media: media, caption: 'x'),
        throwsA(isA<MediaRefusedException>()),
      );
      await expectLater(
        repository.createPost(caption: 'x', media: media),
        throwsA(isA<MediaRefusedException>()),
      );
      expect(uploads, 2);
    });

    test('a failed publish drops the held upload, so a retry uploads '
        'again', () async {
      var posts = 0;
      arrange((options, _) {
        if (options.path == '/api/v1/posts') {
          posts++;
          if (posts == 1) {
            return _json(503, {
              'error': {'code': 'service_unavailable', 'message': 'Down'},
            });
          }
        }
        return suggestionServer(options);
      });

      await repository.suggestTags(media: media, caption: 'x');
      await expectLater(
        repository.createPost(caption: 'x', media: media),
        throwsA(isA<ApiFailure>()),
      );
      await repository.createPost(caption: 'x', media: media);

      final tickets = adapter.requests.where(
        (r) => r.options.path == '/api/v1/media/tickets',
      );
      expect(tickets, hasLength(2));
    });
  });

  test('askForReview sends the appeal token to POST /media/appeals', () async {
    arrange(
      (_, _) => _json(200, {
        'batch_id': 'batch-1',
        'status': 'in_review',
        'message': 'Our team will look at it.',
      }),
    );

    await repository.askForReview('tok-1');

    final sent = adapter.requests.single;
    expect(sent.options.method, 'POST');
    expect(sent.options.path, '/api/v1/media/appeals');
    expect(jsonDecode(sent.body), {'appeal_token': 'tok-1'});
  });

  test('an expired appeal throws its API code', () async {
    arrange(
      (_, _) => _json(410, {
        'error': {
          'code': 'appeal_expired',
          'message': "It's too late to ask for a review. Try another photo.",
        },
      }),
    );

    await expectLater(
      repository.askForReview('tok-1'),
      throwsA(
        isA<ApiFailure>().having((e) => e.code, 'code', 'appeal_expired'),
      ),
    );
  });

  test('deletePost sends DELETE /posts/{id}', () async {
    arrange((_, _) => _empty());

    await repository.deletePost('post-1');

    final sent = adapter.requests.single;
    expect(sent.options.method, 'DELETE');
    expect(sent.options.path, '/api/v1/posts/post-1');
  });

  test("deleting someone else's post throws the no-access error", () async {
    arrange(
      (_, _) => _json(403, {
        'error': {'code': 'forbidden', 'message': 'Only the author can delete'},
      }),
    );

    await expectLater(
      repository.deletePost('post-1'),
      throwsA(isA<NoAccessError>()),
    );
  });
}
