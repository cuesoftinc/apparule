import 'package:apparule/src/features/feed/data/feed_repository_api.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

Map<String, Object?> _designer(String username) => {
  'id': 'des-$username',
  'username': username,
  'display_name': username,
  'avatar_url': null,
  'verified': true,
};

Map<String, Object?> _card(
  String id, {
  String kind = 'image',
  Map<String, Object?>? repostedBy,
  Map<String, Object?>? sponsored,
}) => {
  'id': id,
  'kind': kind,
  'designer': _designer('maisonadaora'),
  'caption': 'Look $id',
  'style_tags': ['runway'],
  'base_price_cents': 4500000,
  'currency': 'NGN',
  'turnaround_days': 14,
  'media': [
    {'id': 'm-$id', 'url': 'https://cdn.example.com/$id.jpg'},
  ],
  'like_count': 3,
  'comment_count': 1,
  'liked': false,
  'saved': false,
  'created_at': '2026-12-05T08:00:00Z',
  if (kind != 'image') 'duration_ms': 5000,
  if (kind != 'image')
    'playback': {
      'state': 'ready',
      'poster_url': 'https://cdn.example.com/$id-poster.jpg',
      'manifest_url': 'https://cdn.example.com/$id.m3u8',
    },
  'reposted_by': ?repostedBy,
  'sponsored': ?sponsored,
};

void main() {
  test('a page maps posts, Reels and who reposted them', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(200, {
        'items': [
          _card('p1'),
          _card(
            'r1',
            kind: 'reel',
            repostedBy: {
              'account': {
                'id': 'a1',
                'username': 'noor',
                'display_name': 'Noor Modest',
              },
              'others': 1,
            },
          ),
          _card('rp1', kind: 'replay'),
        ],
        'next_cursor': null,
      }),
    );
    final items = await FeedRepositoryApi(dio: rig.dio).following();
    expect(items[0], isA<FeedPostItem>());
    expect((items[0] as FeedPostItem).post.id, 'p1');
    expect(items[1], isA<FeedReelItem>());
    expect((items[1] as FeedReelItem).repostedBy, 'Noor Modest');
    // A live replay is a Reel too: it plays, never draws as an empty post.
    expect(items[2], isA<FeedReelItem>());
    expect((items[2] as FeedReelItem).reel.id, 'rp1');
    expect(rig.requests.single.options.queryParameters['tab'], 'following');
  });

  test('a sponsored card keeps its serve id and wraps the post', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(200, {
        'items': [
          _card(
            'p9',
            sponsored: {
              'serve_id': 'serve-1',
              'label': 'Sponsored',
              'advertiser': {
                'id': 'a2',
                'username': 'kente',
                'display_name': 'Kente Studio',
              },
              'expires_at': '2026-12-06T00:00:00Z',
            },
          ),
        ],
        'next_cursor': null,
      }),
    );
    final items = await FeedRepositoryApi(dio: rig.dio).forYou();
    final ad = items.single as FeedSponsoredItem;
    expect(ad.campaignId, 'serve-1');
    expect(ad.post!.id, 'p9');
    expect(rig.requests.single.options.queryParameters['tab'], 'for_you');
  });

  test(
    'pages follow the cursor: page 1 uses the cursor page 0 returned',
    () async {
      final rig = RecordingDio((o, _) {
        final cursor = o.queryParameters['cursor'];
        return jsonReply(200, {
          'items': [_card(cursor == null ? 'p1' : 'p2')],
          'next_cursor': cursor == null ? 'c2' : null,
        });
      });
      final repo = FeedRepositoryApi(dio: rig.dio, pageSize: 1);
      final first = await repo.forYou();
      final second = await repo.forYou(page: 1);
      final third = await repo.forYou(page: 2);
      expect((first.single as FeedPostItem).post.id, 'p1');
      expect((second.single as FeedPostItem).post.id, 'p2');
      expect(third, isEmpty);
      expect(rig.requests, hasLength(2));
      expect(rig.requests.last.options.queryParameters['cursor'], 'c2');
    },
  );

  test('a refresh restarts from the first page', () async {
    var calls = 0;
    final rig = RecordingDio((o, _) {
      calls++;
      return jsonReply(200, {
        'items': [_card('p$calls')],
        'next_cursor': 'next',
      });
    });
    final repo = FeedRepositoryApi(dio: rig.dio);
    await repo.forYou();
    await repo.forYou();
    expect(
      rig.requests.last.options.queryParameters.containsKey('cursor'),
      isFalse,
    );
  });

  test('a failing feed throws instead of showing an empty page', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(500, {
        'error': {
          'code': 'internal',
          'message': 'x',
          'details': <String, Object?>{},
        },
      }),
    );
    await expectLater(
      FeedRepositoryApi(dio: rig.dio).following(),
      throwsA(isA<StateError>()),
    );
  });
}
