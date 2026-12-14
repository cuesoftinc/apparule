import 'dart:io';

import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/data/api_viewer.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/data/upload_failure.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/stories/data/story_json.dart';
import 'package:apparule/src/features/stories/data/story_repository_api.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/in_memory_persistence.dart';
import '../../../../helpers/recording_dio.dart';

Map<String, Object?> _account(String username, {String? avatar}) => {
  'id': 'id-$username',
  'username': username,
  'display_name': username.toUpperCase(),
  'avatar_url': avatar,
  'is_designer': true,
  'verified': false,
};

Map<String, Object?> _story(String id, String author, {bool video = false}) => {
  'id': id,
  'author': _account(author, avatar: 'https://cdn.example.com/$author.jpg'),
  'kind': video ? 'video' : 'photo',
  'media': {
    'url': 'https://cdn.example.com/$id.${video ? 'mp4' : 'jpg'}',
    'poster_url': 'https://cdn.example.com/$id-poster.jpg',
  },
  'audience': 'followers',
  'text_overlay': 'Fitting day',
  'look': {'post_id': 'post-9'},
  'seen': false,
  'created_at': '2026-12-05T08:00:00Z',
  'expires_at': '2026-12-06T08:00:00Z',
};

/// Whether the tray lists the viewer's own row (`own: true`): a story of
/// theirs is up.
var _ownStoryUp = false;

ResponseBody _handle(RequestOptions o, String body) {
  final path = o.path;
  if (path == '/api/v1/me') {
    return jsonReply(200, {'id': 'id-viewer', 'username': 'viewer'});
  }
  if (path == '/api/v1/stories/tray') {
    return jsonReply(200, {
      'items': [
        if (_ownStoryUp)
          {
            'account': _account('viewer'),
            'unseen': false,
            'own': true,
            'latest_at': '2026-12-05T08:00:00Z',
          },
        {
          'account': _account('kente'),
          'unseen': true,
          'latest_at': '2026-12-05T07:00:00Z',
          'has_live': true,
        },
        {
          'account': _account('noor'),
          'unseen': false,
          'latest_at': '2026-12-05T06:00:00Z',
        },
      ],
      'next_cursor': null,
    });
  }
  if (path == '/api/v1/live') {
    return jsonReply(200, {
      'now': [
        {
          'id': 'live-1',
          'host': _account('kente'),
          'title': 't',
          'status': 'live',
        },
      ],
      'upcoming': <Object?>[],
      'replays': <Object?>[],
    });
  }
  if (path == '/api/v1/profiles/kente/stories') {
    return jsonReply(200, {
      'items': [_story('s1', 'kente'), _story('s2', 'kente', video: true)],
    });
  }
  if (path == '/api/v1/profiles/ghost/stories') {
    return jsonReply(404, {
      'error': {
        'code': 'not_found',
        'message': 'none',
        'details': <String, Object?>{},
      },
    });
  }
  if (path == '/api/v1/stories/s1/viewers') {
    return jsonReply(200, {
      'items': [
        {
          'account': _account('noor'),
          'viewed_at': '2026-12-05T09:00:00Z',
          'reaction': 'fire',
          'replied': true,
        },
      ],
      'next_cursor': null,
    });
  }
  if (path == '/api/v1/stories/views') return ResponseBody.fromString('', 204);
  if (path == '/api/v1/stories/s1' && o.method == 'DELETE') {
    return ResponseBody.fromString('', 204);
  }
  if (path == '/api/v1/media/tickets') {
    return jsonReply(201, {
      'id': 'batch-1',
      'kind': 'story',
      'status': 'awaiting_upload',
      'items': <Object?>[],
      'upload': {
        'ticket': 'v1.ticket',
        'url': 'https://uploads.example.com/api/v1/uploads',
        'fields': ['images'],
      },
    });
  }
  if (path == '/api/v1/media/batches/batch-1') {
    return jsonReply(200, {
      'id': 'batch-1',
      'status': 'ready',
      'items': [
        {'id': 'media-1'},
      ],
    });
  }
  if (path == '/api/v1/stories' && o.method == 'POST') {
    return jsonReply(201, _story('s-new', 'viewer'));
  }
  return jsonReply(500, {'unexpected': path});
}

void main() {
  late RecordingDio rig;
  late RecordingDio uploads;
  late StoryRepositoryApi repo;

  setUp(() {
    _ownStoryUp = false;
    rig = RecordingDio(_handle);
    uploads = RecordingDio((o, b) => jsonReply(202, {'ok': true}));
    repo = StoryRepositoryApi(
      dio: rig.dio,
      viewer: ApiViewer(rig.dio),
      uploader: MediaUploader(
        rig.dio,
        pollEvery: Duration.zero,
        uploadDio: uploads.dio,
      ),
    );
  });

  test('the tray puts live first, then the own ring, then the rest', () async {
    final tray = await repo.tray();
    expect(tray.map((e) => '${e.username}:${e.kind.name}'), <String>[
      'kente:live',
      'viewer:own',
      'noor:seen',
    ]);
    expect(tray.first.liveStreamId, 'live-1');
  });

  test('the own ring says whether a story of the viewer is up', () async {
    StoryTrayEntry own(List<StoryTrayEntry> tray) =>
        tray.singleWhere((e) => e.kind == StoryTrayKind.own);

    // No own row from the server: the ring stands in, with nothing up.
    expect(own(await repo.tray()).hasStory, isFalse);

    _ownStoryUp = true;
    final tray = await repo.tray();
    expect(tray.map((e) => '${e.username}:${e.kind.name}'), <String>[
      'kente:live',
      'viewer:own',
      'noor:seen',
    ]);
    expect(own(tray).hasStory, isTrue);
  });

  test('with photos off Home keeps the Your Story the server lists', () async {
    final container = ProviderContainer(
      overrides: <Override>[
        ...fakeRepositoryOverrides(
          persistenceService: InMemoryPersistenceService(),
          storyRepository: repo,
        ),
        capabilitiesAre(const Capabilities(uploadsImages: false)),
      ],
    );
    addTearDown(container.dispose);
    Future<int> ownRings() async => (await container.read(
      homeStoryTrayProvider.future,
    )).where((e) => e.kind == StoryTrayKind.own).length;

    expect(await ownRings(), 0);
    expect(await container.read(ownStoryUpProvider.future), isFalse);

    _ownStoryUp = true;
    container
      ..invalidate(homeStoryTrayProvider)
      ..invalidate(ownStoryUpProvider);
    expect(await ownRings(), 1);
    expect(await container.read(ownStoryUpProvider.future), isTrue);
  });

  test('a group maps photo and video stories to their stills', () async {
    final group = await repo.group('kente');
    expect(group.items.map((i) => i.id), <String>['s1', 's2']);
    expect(group.items.first.mediaAsset, 'https://cdn.example.com/s1.jpg');
    expect(
      group.items.last.mediaAsset,
      'https://cdn.example.com/s2-poster.jpg',
    );
    expect(group.items.first.videoUrl, isNull);
    expect(group.items.last.videoUrl, 'https://cdn.example.com/s2.mp4');
    expect(group.items.first.caption, 'Fitting day');
    expect(group.items.first.lookPostId, 'post-9');
    expect(group.items.first.isOwn, isFalse);
  });

  test('a tagged look shows its price only in its own currency', () {
    String? label(Map<String, Object?> price) =>
        storyFromJson(<String, dynamic>{
          ..._story('s9', 'kente'),
          'look': <String, Object?>{
            'post_id': 'post-9',
            'caption': 'Teal Kaftan',
            'price': price,
          },
        }, viewer: 'viewer').lookLabel;
    expect(
      label({'amount_minor': 7200, 'currency': 'GBP'}),
      'Teal Kaftan · £72',
    );
    expect(label({'amount_minor': 7200}), 'Teal Kaftan');
  });

  test('a group with no allowed stories is a not-found', () async {
    await expectLater(
      repo.group('ghost'),
      throwsA(predicate<Object>(isNotFound)),
    );
  });

  test('viewers carry the reaction and whether they replied', () async {
    final viewers = (await repo.viewersPage('s1')).items;
    expect(viewers.single.username, 'noor');
    expect(viewers.single.reaction, 'fire');
    expect(viewers.single.replied, isTrue);
  });

  test('markSeen posts the id to the batch route', () async {
    await repo.markSeen('s1');
    final sent = rig.requests.last;
    expect(sent.options.path, '/api/v1/stories/views');
    expect(sent.body, contains('"ids":["s1"]'));
  });

  test('delete removes the story', () async {
    await repo.delete('s1');
    expect(rig.requests.last.options.method, 'DELETE');
  });

  test(
    'post reserves a ticket, uploads, waits for ready, then publishes',
    () async {
      final file = File('${Directory.systemTemp.path}/story_test.jpg')
        ..writeAsBytesSync(<int>[1, 2, 3]);
      addTearDown(file.deleteSync);
      final item = await repo.post(mediaAsset: file.path, caption: 'Hi');
      expect(item.id, 's-new');
      expect(item.isOwn, isTrue);
      expect(
        rig.requests.map((r) => '${r.options.method} ${r.options.path}'),
        containsAllInOrder(<String>[
          'POST /api/v1/media/tickets',
          'GET /api/v1/media/batches/batch-1',
          'POST /api/v1/stories',
        ]),
      );
      final ticket = rig.requests.firstWhere(
        (r) => r.options.path == '/api/v1/media/tickets',
      );
      expect(ticket.body, contains('"kind":"story"'));
      final upload = uploads.requests.single;
      expect(upload.options.headers['Upload-Ticket'], 'v1.ticket');
      final create = rig.requests.last;
      expect(create.body, contains('"media_id":"media-1"'));
      expect(create.body, contains('"text_overlay":"Hi"'));
    },
  );

  test('the first upload after a quiet spell waits for the safety check, '
      'and says so', () async {
    var sends = 0;
    final cold = RecordingDio(
      (o, b) => ++sends <= 2
          ? jsonReply(503, {
              'error': {
                'code': 'service_unavailable',
                'message': 'Uploads are temporarily unavailable',
                'details': {'reason': 'moderation_unavailable'},
              },
            })
          : jsonReply(202, {'ok': true}),
    );
    final waiting = StoryRepositoryApi(
      dio: rig.dio,
      viewer: ApiViewer(rig.dio),
      uploader: MediaUploader(
        rig.dio,
        pollEvery: Duration.zero,
        safetyRetry: Duration.zero,
        uploadDio: cold.dio,
      ),
    );
    final file = File('${Directory.systemTemp.path}/story_cold.jpg')
      ..writeAsBytesSync(<int>[1, 2, 3]);
    addTearDown(file.deleteSync);
    final stages = <StoryPostStage>[];
    final item = await waiting.post(
      mediaAsset: file.path,
      onStage: (stage, _) => stages.add(stage),
    );
    expect(item.id, 's-new');
    expect(cold.requests, hasLength(3), reason: 'the same file, sent again');
    expect(
      stages.where((s) => s == StoryPostStage.safetyStarting),
      hasLength(2),
    );
    expect(stages.last, StoryPostStage.checking);
  });

  test('the wait is bounded; then the 503 stands', () async {
    final cold = RecordingDio(
      (o, b) => jsonReply(503, {
        'error': {
          'code': 'service_unavailable',
          'message': 'Uploads are temporarily unavailable',
          'details': {'reason': 'moderation_unavailable'},
        },
      }),
    );
    final uploader = MediaUploader(
      rig.dio,
      pollEvery: Duration.zero,
      safetyWait: const Duration(milliseconds: 60),
      safetyRetry: const Duration(milliseconds: 20),
      uploadDio: cold.dio,
    );
    final file = File('${Directory.systemTemp.path}/story_cold2.jpg')
      ..writeAsBytesSync(<int>[1, 2, 3]);
    addTearDown(file.deleteSync);
    await expectLater(
      uploader.upload(UploadSource(file.path), kind: 'story'),
      throwsA(
        isA<UploadFailure>()
            .having((e) => e.kind, 'kind', UploadFailureKind.unavailable)
            .having((e) => e.status, 'status', 503),
      ),
    );
    expect(cold.requests.length, inInclusiveRange(2, 4));
  });
}
