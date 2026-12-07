import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/features/feed/data/post_repository_api.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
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
    repository = PostRepositoryApi(dio: dio, fallback: PostRepositoryFake());
  }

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

  test('explore sends the tag and near_me; a query adds designers', () async {
    arrange((options, _) {
      if (options.path == '/api/v1/designers') {
        return _json(200, {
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
          'next_cursor': null,
        });
      }
      return _json(200, {
        'items': [_post()],
        'next_cursor': null,
      });
    });

    final results = await repository.explore(
      query: ' agbada ',
      tag: 'runway',
      nearMe: true,
    );

    final explore = adapter.requests.first.options;
    expect(explore.path, '/api/v1/explore');
    expect(explore.queryParameters['q'], 'agbada');
    expect(explore.queryParameters['tags'], 'runway');
    expect(explore.queryParameters['near_me'], '1');
    expect(results.posts, hasLength(1));
    expect(results.designers.single.locality, 'Lagos, Nigeria');
    expect(results.designers.single.viewerFollows, isTrue);
  });

  test('an empty query skips the designer search', () async {
    arrange((_, _) => _json(200, {'items': <Object?>[], 'next_cursor': null}));

    final results = await repository.explore();

    expect(adapter.requests.map((r) => r.options.path), ['/api/v1/explore']);
    expect(results.posts, isEmpty);
    expect(
      adapter.requests.single.options.queryParameters.containsKey('q'),
      isFalse,
    );
  });

  test('toggleLike POSTs a like on an unliked post, then rereads it', () async {
    var liked = false;
    arrange((options, _) {
      if (options.method == 'POST' && options.path.endsWith('/like')) {
        liked = true;
        return _empty();
      }
      return _json(200, _post(liked: liked));
    });

    final updated = await repository.toggleLike('post-1');

    expect(
      adapter.requests.map((r) => '${r.options.method} ${r.options.path}'),
      <String>[
        'GET /api/v1/posts/post-1',
        'POST /api/v1/posts/post-1/like',
        'GET /api/v1/posts/post-1',
      ],
    );
    expect(updated.liked, isTrue);
    expect(updated.likeCount, 5);
  });

  test('toggleSave DELETEs a save on a saved post', () async {
    arrange((options, _) {
      if (options.method == 'DELETE') return _empty();
      return _json(
        200,
        _post(saved: options.method == 'GET' && adapter.requests.length == 1),
      );
    });

    await repository.toggleSave('post-1');

    expect(adapter.requests[1].options.method, 'DELETE');
    expect(adapter.requests[1].options.path, '/api/v1/posts/post-1/save');
  });

  test('a post carries its save and share counts', () async {
    arrange((_, _) => _json(200, _post(saved: true)));

    final post = await repository.post('post-1');

    expect(post.saveCount, 3);
    expect(post.shareCount, 6);
    expect(post.saved, isTrue);
  });

  test('toggleSave reads the new save count back', () async {
    arrange((options, _) {
      if (options.method == 'POST') return _empty();
      return _json(200, _post(saved: adapter.requests.length > 1));
    });

    final updated = await repository.toggleSave('post-1');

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

    final list = await repository.comments('post-1');
    final added = await repository.addComment('post-1', 'Thanks');

    expect(list.map((c) => c.id), ['c1']);
    expect(added.id, 'c3');
    expect(jsonDecode(adapter.requests.last.body), {'body': 'Thanks'});
  });

  test('savedPosts and postsBy read their own endpoints', () async {
    arrange(
      (_, _) => _json(200, {
        'items': [_post()],
        'next_cursor': null,
      }),
    );

    await repository.savedPosts();
    await repository.postsBy('maisonadaora');

    expect(adapter.requests.map((r) => r.options.path), <String>[
      '/api/v1/me/saved',
      '/api/v1/profiles/maisonadaora/posts',
    ]);
  });

  test('repostsOf reads the reposts endpoint and drops Reels', () async {
    arrange(
      (_, _) => _json(200, {
        'items': [
          {..._post(), 'kind': 'image'},
          {..._post(), 'id': 'reel-1', 'kind': 'reel'},
        ],
        'next_cursor': null,
      }),
    );

    final posts = await repository.repostsOf('maisonadaora');

    expect(
      adapter.requests.single.options.path,
      '/api/v1/profiles/maisonadaora/reposts',
    );
    expect(posts.map((p) => p.id), <String>['post-1']);
  });

  test('taggedIn reads the tagged endpoint', () async {
    arrange(
      (_, _) => _json(200, {
        'items': [
          {..._post(), 'id': 'post-7', 'kind': 'image'},
          {..._post(), 'id': 'reel-2', 'kind': 'reel'},
        ],
        'next_cursor': null,
      }),
    );

    final posts = await repository.taggedIn('ibukun');

    expect(
      adapter.requests.single.options.path,
      '/api/v1/profiles/ibukun/tagged',
    );
    expect(posts.map((p) => p.id), <String>['post-7']);
  });

  test('stories have no endpoint and answer from the fallback', () async {
    arrange((_, _) => _empty());

    final rail = await repository.storyRail();

    expect(adapter.requests, isEmpty);
    expect(rail, isNotNull);
  });
}
