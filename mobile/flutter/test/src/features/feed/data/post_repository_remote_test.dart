import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apparule/src/features/feed/data/post_repository_remote.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Dio dio;
  late _MockAdapter adapter;
  late PostRepositoryRemote repository;
  final fixedNow = DateTime.utc(2026, 7, 20, 12, 0);

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.test'));
    adapter = _MockAdapter();
    dio.httpClientAdapter = adapter;
    repository = PostRepositoryRemote(
      dio: dio,
      now: () => fixedNow,
      pollInterval: Duration.zero,
    );
  });

  group('homeFeed and storyRail', () {
    test('homeFeed parses posts and tracks liked/saved state', () async {
      adapter.onGet('/api/v1/feed', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'post-1',
                'designer': <String, dynamic>{
                  'id': 'des-1',
                  'username': 'amara.designs',
                  'display_name': 'Amara Okafor',
                  'avatar_url': '/demo/amara.jpg',
                  'verified': true,
                },
                'caption': 'Aso Oke set',
                'style_tags': <dynamic>['traditional'],
                'media': <dynamic>[
                  <String, dynamic>{
                    'url': '/demo/aso-oke.jpg',
                    'alt_text': 'Aso Oke set',
                  },
                ],
                'like_count': 10,
                'comment_count': 2,
                'created_at': '2026-07-20T10:00:00Z',
                'liked': true,
                'saved': false,
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final posts = await repository.homeFeed();
      expect(posts, hasLength(1));
      final post = posts.first;
      expect(post.id, 'post-1');
      expect(post.designer.username, 'amara.designs');
      expect(post.liked, isTrue);
      expect(post.saved, isFalse);
    });

    test('storyRail derives entries from feed and marks unseen/fresh',
        () async {
      adapter.onGet('/api/v1/feed', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'post-fresh',
                'designer': <String, dynamic>{
                  'id': 'des-1',
                  'username': 'amara.designs',
                  'display_name': 'Amara',
                },
                'caption': 'Fresh post',
                'created_at': '2026-07-20T11:00:00Z', // 1 hour ago
              },
              <String, dynamic>{
                'id': 'post-old',
                'designer': <String, dynamic>{
                  'id': 'des-2',
                  'username': 'bisi.tailor',
                  'display_name': 'Bisi',
                },
                'caption': 'Old post',
                'created_at': '2026-07-15T10:00:00Z', // 5 days ago
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final rail = await repository.storyRail();
      expect(rail, hasLength(2));
      final amara = rail.firstWhere((r) => r.username == 'amara.designs');
      final bisi = rail.firstWhere((r) => r.username == 'bisi.tailor');
      expect(amara.unseen, isTrue);
      expect(bisi.unseen, isFalse);

      await repository.markStorySeen('amara.designs');
      final updatedRail = await repository.storyRail();
      final amaraAfter =
          updatedRail.firstWhere((r) => r.username == 'amara.designs');
      expect(amaraAfter.unseen, isFalse);
    });
  });

  group('explore and post detail', () {
    test('explore sends filter query params and parses results', () async {
      adapter.onGet('/api/v1/explore', (options) {
        expect(options.queryParameters['q'], 'kaftan');
        expect(options.queryParameters['tags'], 'modern');
        expect(options.queryParameters['near_me'], '1');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'post-kaftan',
                'designer': <String, dynamic>{
                  'id': 'des-3',
                  'username': 'tunde.styles',
                  'display_name': 'Tunde',
                },
                'caption': 'Modern Kaftan',
              },
            ],
            'designers': <dynamic>[
              <String, dynamic>{
                'username': 'tunde.styles',
                'display_name': 'Tunde Styles',
                'locality': 'Ikeja',
                'verified': true,
                'viewer_follows': false,
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final results = await repository.explore(
        query: 'kaftan',
        tag: 'modern',
        nearMe: true,
      );

      expect(results.posts, hasLength(1));
      expect(results.posts.first.id, 'post-kaftan');
      expect(results.designers, hasLength(1));
      expect(results.designers.first.username, 'tunde.styles');
    });

    test('post fetches post detail by id', () async {
      adapter.onGet('/api/v1/posts/post-123', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'post-123',
            'caption': 'Special agbada',
            'designer': <String, dynamic>{
              'id': 'des-1',
              'username': 'amara.designs',
              'display_name': 'Amara',
            },
            'like_count': 15,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final post = await repository.post('post-123');
      expect(post.id, 'post-123');
      expect(post.caption, 'Special agbada');
      expect(post.likeCount, 15);
    });
  });

  group('engagement: like, save, follow', () {
    test('toggleLike calls POST then DELETE', () async {
      var postLikeCount = 0;
      var deleteLikeCount = 0;

      adapter.onPost('/api/v1/posts/p-1/like', (options) {
        postLikeCount++;
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'p-1',
            'caption': '',
            'like_count': 1,
            'liked': true,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onDelete('/api/v1/posts/p-1/like', (options) {
        deleteLikeCount++;
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'p-1',
            'caption': '',
            'like_count': 0,
            'liked': false,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final liked = await repository.toggleLike('p-1');
      expect(liked.liked, isTrue);
      expect(postLikeCount, 1);

      final unliked = await repository.toggleLike('p-1');
      expect(unliked.liked, isFalse);
      expect(deleteLikeCount, 1);
    });

    test('toggleSave calls POST then DELETE', () async {
      var savePostCount = 0;
      var saveDeleteCount = 0;

      adapter.onPost('/api/v1/posts/p-2/save', (options) {
        savePostCount++;
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'p-2',
            'caption': '',
            'saved': true,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onDelete('/api/v1/posts/p-2/save', (options) {
        saveDeleteCount++;
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'p-2',
            'caption': '',
            'saved': false,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final saved = await repository.toggleSave('p-2');
      expect(saved.saved, isTrue);
      expect(savePostCount, 1);

      final unsaved = await repository.toggleSave('p-2');
      expect(unsaved.saved, isFalse);
      expect(saveDeleteCount, 1);
    });

    test('setFollow calls POST for true and DELETE for false', () async {
      var followCount = 0;
      var unfollowCount = 0;

      adapter.onPost('/api/v1/follows/tunde.styles', (options) {
        followCount++;
        return ResponseBody.fromString('', 204);
      });

      adapter.onDelete('/api/v1/follows/tunde.styles', (options) {
        unfollowCount++;
        return ResponseBody.fromString('', 204);
      });

      await repository.setFollow('tunde.styles', follow: true);
      expect(followCount, 1);

      await repository.setFollow('tunde.styles', follow: false);
      expect(unfollowCount, 1);
    });
  });

  group('comments and comment likes', () {
    test('comments fetches list of comments for post', () async {
      adapter.onGet('/api/v1/posts/post-1/comments', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'cmt-1',
                'post_id': 'post-1',
                'author': <String, dynamic>{
                  'id': 'acc-1',
                  'username': 'kiki.adeyemi',
                },
                'body': 'Awesome fit!',
                'like_count': 3,
                'liked': false,
                'created_at': '2026-07-20T10:00:00Z',
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final comments = await repository.comments('post-1');
      expect(comments, hasLength(1));
      expect(comments.first.body, 'Awesome fit!');
      expect(comments.first.author.username, 'kiki.adeyemi');
    });

    test('addComment posts new comment with optional parentId', () async {
      adapter.onPost('/api/v1/posts/post-1/comments', (options) {
        final body = options.data as Map<String, dynamic>;
        expect(body['body'], 'Thanks!');
        expect(body['parent_id'], 'cmt-1');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'cmt-2',
            'post_id': 'post-1',
            'author': <String, dynamic>{
              'id': 'acc-2',
              'username': 'amara.designs',
            },
            'body': 'Thanks!',
            'parent_id': 'cmt-1',
            'created_at': '2026-07-20T10:05:00Z',
          }),
          201,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final comment = await repository.addComment(
        'post-1',
        'Thanks!',
        parentId: 'cmt-1',
      );
      expect(comment.id, 'cmt-2');
      expect(comment.parentId, 'cmt-1');
    });

    test('toggleCommentLike toggles like state', () async {
      adapter.onPost('/api/v1/comments/cmt-1/like', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'cmt-1',
            'like_count': 4,
            'liked': true,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onDelete('/api/v1/comments/cmt-1/like', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'cmt-1',
            'like_count': 3,
            'liked': false,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final liked = await repository.toggleCommentLike('cmt-1');
      expect(liked.liked, isTrue);

      final unliked = await repository.toggleCommentLike('cmt-1');
      expect(unliked.liked, isFalse);
    });
  });

  group('reports and profiles', () {
    test('reportPost sends moderation report payload', () async {
      var reported = false;
      adapter.onPost('/api/v1/reports', (options) {
        final data = options.data as Map<String, dynamic>;
        expect(data['subject_kind'], 'post');
        expect(data['subject_id'], 'p-100');
        expect(data['reason'], 'inappropriate');
        expect(data['detail'], 'Misleading image');
        reported = true;
        return ResponseBody.fromString('', 201);
      });

      await repository.reportPost(
        'p-100',
        ReportReason.inappropriate,
        detail: 'Misleading image',
      );
      expect(reported, isTrue);
    });

    test('publicProfile handles designer profile payload', () async {
      adapter.onGet('/api/v1/profiles/amara.designs', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'kind': 'designer',
            'designer': <String, dynamic>{
              'username': 'amara.designs',
              'display_name': 'Amara Okafor',
              'locality': 'Lagos Island',
              'bio': 'Luxury bespoke',
              'verified': true,
              'posts_count': 15,
              'followers_count': 120,
              'following_count': 10,
            },
            'viewer_follows': true,
            'viewer_is_self': false,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final profile = await repository.publicProfile('amara.designs');
      expect(profile.username, 'amara.designs');
      expect(profile.isDesigner, isTrue);
      expect(profile.postsCount, 15);
      expect(profile.viewerFollows, isTrue);
    });

    test('postsBy, likedPosts, savedPosts, followersOf, followingOf', () async {
      adapter.onGet('/api/v1/profiles/amara.designs/posts', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{'id': 'p-by-amara'},
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onGet('/api/v1/me/liked', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{'id': 'p-liked'},
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onGet('/api/v1/me/saved', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{'id': 'p-saved'},
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onGet('/api/v1/profiles/amara.designs/followers', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'username': 'kiki.adeyemi',
                'display_name': 'Kiki',
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onGet('/api/v1/profiles/amara.designs/following', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'username': 'tunde.styles',
                'display_name': 'Tunde',
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final posts = await repository.postsBy('amara.designs');
      expect(posts, hasLength(1));

      final liked = await repository.likedPosts();
      expect(liked, hasLength(1));

      final saved = await repository.savedPosts();
      expect(saved, hasLength(1));

      final followers = await repository.followersOf('amara.designs');
      expect(followers, hasLength(1));

      final following = await repository.followingOf('amara.designs');
      expect(following, hasLength(1));
    });
  });

  group('createPost and composer media batches', () {
    test('createPost throws when media count is 0 or >10', () async {
      expect(
        () => repository.createPost(
          caption: 'Empty',
          media: const <PostMedia>[],
        ),
        throwsStateError,
      );

      final elevenItems = List<PostMedia>.generate(
        11,
        (i) => PostMedia(url: '/demo/$i.jpg', altText: 'Alt $i'),
      );
      expect(
        () => repository.createPost(
          caption: 'Too many',
          media: elevenItems,
        ),
        throwsStateError,
      );
    });

    test('createPost with remote URLs posts directly', () async {
      adapter.onPost('/api/v1/posts', (options) {
        final data = options.data as Map<String, dynamic>;
        expect(data['caption'], 'Summer Collection');
        expect(data['snapshot_session_id'], 'sess-123');
        final media = data['media'] as List<dynamic>;
        expect(media, hasLength(1));
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'new-post-1',
            'caption': 'Summer Collection',
            'snapshot_session_id': 'sess-123',
          }),
          201,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final created = await repository.createPost(
        caption: 'Summer Collection',
        media: const <PostMedia>[
          PostMedia(url: '/demo/outfit.jpg', altText: 'Outfit'),
        ],
        snapshotSessionId: 'sess-123',
      );
      expect(created.id, 'new-post-1');
      expect(created.snapshotSessionId, 'sess-123');
    });

    test('createPost with local files reserves ticket, uploads, and polls',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('post_test_');
      final tempFile = File('${tempDir.path}/outfit.jpg');
      await tempFile.writeAsBytes(Uint8List.fromList(<int>[1, 2, 3]));

      try {
        adapter.onPost('/api/v1/media/tickets', (options) {
          final data = options.data as Map<String, dynamic>;
          expect(data['count'], 1);
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'id': 'batch-99',
              'upload': <String, dynamic>{
                'url': 'https://api.test/uploads',
                'ticket': 'ticket-abc',
              },
            }),
            201,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>[Headers.jsonContentType],
            },
          );
        });

        adapter.onPost('https://api.test/uploads', (options) {
          expect(options.headers['Upload-Ticket'], 'ticket-abc');
          return ResponseBody.fromString('', 200);
        });

        adapter.onGet('/api/v1/media/batches/batch-99', (options) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'id': 'batch-99',
              'status': 'ready',
              'items': <dynamic>[
                <String, dynamic>{
                  'id': 'media-1',
                  'url': 'https://storage.test/media-1.jpg',
                },
              ],
            }),
            200,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>[Headers.jsonContentType],
            },
          );
        });

        adapter.onPost('/api/v1/posts', (options) {
          final data = options.data as Map<String, dynamic>;
          final media = data['media'] as List<dynamic>;
          final first = media.first as Map<String, dynamic>;
          expect(first['url'], 'https://storage.test/media-1.jpg');
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'id': 'post-uploaded',
              'caption': 'With local photo',
            }),
            201,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>[Headers.jsonContentType],
            },
          );
        });

        final post = await repository.createPost(
          caption: 'With local photo',
          media: <PostMedia>[
            PostMedia(url: tempFile.path, altText: 'Local photo'),
          ],
        );
        expect(post.id, 'post-uploaded');
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}

class _MockAdapter implements HttpClientAdapter {
  final Map<String, ResponseBody Function(RequestOptions options)> _handlers =
      <String, ResponseBody Function(RequestOptions options)>{};

  void onGet(
    String path,
    ResponseBody Function(RequestOptions options) handler,
  ) {
    _handlers['GET $path'] = handler;
  }

  void onPost(
    String path,
    ResponseBody Function(RequestOptions options) handler,
  ) {
    _handlers['POST $path'] = handler;
  }

  void onDelete(
    String path,
    ResponseBody Function(RequestOptions options) handler,
  ) {
    _handlers['DELETE $path'] = handler;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final key = '${options.method} ${options.path}';
    final handler = _handlers[key];
    if (handler != null) {
      return handler(options);
    }

    // Try path without base URL if full URL was sent.
    for (final entry in _handlers.entries) {
      if (key.endsWith(entry.key.split(' ').last) &&
          key.startsWith(entry.key.split(' ').first)) {
        return entry.value(options);
      }
    }

    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{
        'error': <String, dynamic>{
          'code': 'not_found',
          'message': 'No mock for $key',
        },
      }),
      404,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
