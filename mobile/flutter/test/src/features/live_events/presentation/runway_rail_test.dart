import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/data/live_repository_api.dart';
import 'package:apparule/src/features/live_events/presentation/runway_rail.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/stub_dio.dart';

void main() {
  test("an event card draws its host's served avatar", () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
      ..httpClientAdapter = StubAdapter((options, body) {
        return switch (options.path) {
          '/api/v1/live' => stubJson(200, <String, Object?>{
            'now': <Object?>[],
            'upcoming': <Object?>[],
          }),
          '/api/v1/events' => stubJson(200, <String, Object?>{
            'items': <Object?>[
              <String, Object?>{
                'id': 'e-1',
                'title': 'Spring Show',
                'host': <String, Object?>{
                  'id': 'a-1',
                  'username': 'ada.designs',
                  'display_name': 'Ada Designs',
                  'avatar_url': 'https://cdn.example.com/ada.jpg',
                  'is_designer': true,
                },
                'starts_at': '2027-03-01T18:00:00Z',
                'venue': <String, Object?>{'name': 'Hall', 'city': 'Accra'},
              },
              <String, Object?>{
                'id': 'e-2',
                'title': 'Open Studio',
                'host': <String, Object?>{
                  'id': 'a-2',
                  'username': 'no.photo',
                  'display_name': 'No Photo',
                  'avatar_url': null,
                },
                'starts_at': '2027-03-02T18:00:00Z',
              },
            ],
            'next_cursor': null,
          }),
          _ => stubJson(404, <String, Object?>{}),
        };
      });
    final container = ProviderContainer(
      overrides: <Override>[
        liveRepositoryProvider.overrideWithValue(LiveRepositoryApi(dio: dio)),
        eventRepositoryProvider.overrideWithValue(EventRepositoryApi(dio: dio)),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(runwayRailProvider, (_, _) {});
    addTearDown(sub.close);

    final cards = await container.read(runwayRailProvider.future);

    expect(cards.map((c) => c.id), <String>['e-1', 'e-2']);
    expect(cards.first.hostAvatarAsset, 'https://cdn.example.com/ada.jpg');
    expect(cards.last.hostAvatarAsset, isEmpty);
  });
}
