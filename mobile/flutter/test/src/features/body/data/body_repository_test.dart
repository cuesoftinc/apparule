import 'dart:convert';

import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

const _women = <String, double>{
  'shoulder': 38.1,
  'bust': 92.7,
  'waist': 73.7,
  'hip': 104.1,
  'trouser_length': 101.6,
};

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.body);

  final Map<String, dynamic> body;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Answers each ask with the next body, the last one for every ask after.
class _SequenceAdapter extends _StubAdapter {
  _SequenceAdapter(this.answers) : super(const <String, dynamic>{});

  final List<Map<String, dynamic>> answers;
  int asked = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final answer = answers[asked < answers.length ? asked : answers.length - 1];
    asked++;
    return ResponseBody.fromString(
      jsonEncode(answer),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }
}

class _PathAdapter extends _StubAdapter {
  _PathAdapter(this.byPath) : super(const <String, dynamic>{});

  final Map<String, Map<String, dynamic>> byPath;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode(byPath[options.path]),
    200,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
    },
  );
}

class _StubMeasurements extends Fake implements MeasurementRepository {
  _StubMeasurements(this.sessions);

  final List<MeasurementSession> sessions;

  @override
  Future<List<MeasurementSession>> vaultSessions() async => sessions;
}

MeasurementSession _session(
  String id,
  String method,
  Map<String, double> cm, {
  double? height = 172.7,
}) => MeasurementSession(
  id: id,
  method: method,
  status: SessionStatus.complete,
  createdAt: DateTime(2026, 12, 4),
  inputHeightCm: height,
  measurements: <Measurement>[
    for (final entry in cm.entries)
      Measurement(
        id: '$id-${entry.key}',
        name: entry.key,
        valueCm: entry.value,
      ),
  ],
);

void main() {
  group('bodyFromSessions', () {
    test('builds the body from the newest scan with every measure', () {
      final body = bodyFromSessions(<BodySource>[
        (method: 'mediapipe_2d_v2', heightCm: 172.7, measurementsCm: _women),
      ]);
      expect(body, isNotNull);
      expect(body!.torsoRegion, BodyRegion.bust);
      expect(body.torsoCm, 92.7);
      expect(body.hipCm, 104.1);
      expect(body.heightCm, 172.7);
      expect(body.photoCount, 2);
      expect(body.accuracyCm, isNull);
    });

    test('a scan without hip builds no body (C24)', () {
      final body = bodyFromSessions(<BodySource>[
        (
          method: 'mediapipe_2d_v2',
          heightCm: 168,
          measurementsCm: <String, double>{
            for (final e in _women.entries)
              if (e.key != 'hip') e.key: e.value,
          },
        ),
      ]);
      expect(body, isNull);
    });

    test('a manual session builds a body once it carries a height (R130)', () {
      final body = bodyFromSessions(<BodySource>[
        (method: 'manual', heightCm: 172.7, measurementsCm: _women),
      ]);
      expect(body?.heightCm, 172.7);
      expect(body?.torsoCm, 92.7);
      expect(
        bodyFromSessions(<BodySource>[
          (method: 'manual', heightCm: null, measurementsCm: _women),
        ]),
        isNull,
        reason: 'an older tape entry has no height',
      );
    });

    test('skips a scan without a height or a measure, takes the next', () {
      final body = bodyFromSessions(<BodySource>[
        (method: 'mediapipe_2d_v2', heightCm: null, measurementsCm: _women),
        (
          method: 'mediapipe_2d_v2',
          heightCm: 170,
          measurementsCm: <String, double>{'bust': 90},
        ),
        (method: 'mediapipe_2d', heightCm: 168, measurementsCm: _women),
      ]);
      expect(body?.heightCm, 168);
    });

    test('the men template reads the chest into the torso slot', () {
      final body = bodyFromSessions(<BodySource>[
        (
          method: 'mediapipe_2d_v2',
          heightCm: 180,
          measurementsCm: <String, double>{
            'shoulder': 47,
            'chest': 101.5,
            'waist': 86.5,
            'hip': 100,
            'trouser_length': 104,
          },
        ),
      ]);
      expect(body?.torsoRegion, BodyRegion.chest);
      expect(body?.measurementAt(BodyRegion.chest), 101.5);
      expect(body?.measurementAt(BodyRegion.bust), isNull);
    });
  });

  test('a body built from sessions draws no views unless given some', () {
    final body = bodyFromSessions(<BodySource>[
      (method: 'mediapipe_2d_v2', heightCm: 172.7, measurementsCm: _women),
    ]);
    expect(body?.renders.front, isNull);
    expect(
      const BodyProfile(
        heightCm: 1,
        torsoCm: 1,
        waistCm: 1,
        hipCm: 1,
        shoulderCm: 1,
        trouserLengthCm: 1,
      ).renders.front,
      isNull,
    );
  });

  group('BodyRepositoryVault', () {
    test('reads the newest scan through the measurement repository', () async {
      final repo = BodyRepositoryVault(
        _StubMeasurements(<MeasurementSession>[
          _session('manual', 'manual', _women, height: null),
          _session('scan', 'mediapipe_2d_v2', _women),
        ]),
      );
      expect((await repo.currentBody())?.torsoCm, 92.7);
    });

    test('draws the sample body of the account’s choice (R118)', () async {
      final scans = _StubMeasurements(<MeasurementSession>[
        _session('scan', 'mediapipe_2d_v2', _women),
      ]);
      for (final (choice, sex, file) in <(BodyChoice, String, String)>[
        (BodyChoice.women, 'women', 'body-sample.glb'),
        (BodyChoice.men, 'men', 'body-sample-men.glb'),
        (BodyChoice.neutral, 'neutral', 'body-sample-neutral.glb'),
      ]) {
        final model = await BodyRepositoryVault(
          scans,
          () async => choice,
        ).body3d();
        expect(model?.sex, sex, reason: choice.name);
        expect(model?.url, endsWith(file), reason: choice.name);
      }
      for (final choice in BodyChoice.values) {
        final body = await BodyRepositoryVault(
          scans,
          () async => choice,
        ).currentBody();
        expect(
          body?.renders.front,
          endsWith(
            choice == BodyChoice.women
                ? 'render-front.jpg'
                : 'front-${choice == BodyChoice.men ? 'men' : 'neutral'}.jpg',
          ),
          reason: choice.name,
        );
      }
      // No account to ask: the chosen woman, as before the choice existed.
      expect((await BodyRepositoryVault(scans).body3d())?.sex, 'women');
    });

    test('is null while the vault holds no scan', () async {
      final repo = BodyRepositoryVault(
        _StubMeasurements(<MeasurementSession>[]),
      );
      expect(await repo.currentBody(), isNull);
    });
  });

  group('BodyRepositoryApi', () {
    Map<String, dynamic> page(List<Map<String, dynamic>> items) =>
        <String, dynamic>{'items': items, 'next_cursor': null};

    Map<String, dynamic> wire(
      String status,
      String method,
      double? height,
      Map<String, double> cm,
    ) => <String, dynamic>{
      'id': '$status-$method',
      'status': status,
      'method': method,
      'input_height_cm': height,
      'measurements': <Map<String, dynamic>>[
        for (final entry in cm.entries)
          <String, dynamic>{'name': entry.key, 'value_cm': entry.value},
      ],
    };

    test('GETs /api/v1/me/sessions and maps the newest saved scan', () async {
      final adapter = _StubAdapter(
        page(<Map<String, dynamic>>[
          wire('pending_save', 'mediapipe_2d_v2', 190, _women),
          wire('complete', 'mediapipe_2d_v2', 172.7, _women),
        ]),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final body = await BodyRepositoryApi(dio).currentBody();
      expect(adapter.last?.method, 'GET');
      expect(adapter.last?.path, '/api/v1/me/sessions');
      expect(body?.heightCm, 172.7);
      expect(body?.waistCm, 73.7);
      // The API stores no rendered views: no dev bundle stand-ins either.
      expect(body?.renders.front, isNull);
      expect(body?.renders.side, isNull);
      expect(body?.renders.back, isNull);
      expect(body?.modelUrl, isNull);
    });

    test("a session's served views draw the body it measures", () async {
      final adapter = _StubAdapter(
        page(<Map<String, dynamic>>[
          // A manual session without a height builds no body, so its views
          // are not used.
          <String, dynamic>{
            ...wire('complete', 'manual', null, _women),
            'views': <String, dynamic>{'front_url': 'https://cdn/x.jpg'},
          },
          <String, dynamic>{
            ...wire('complete', 'mediapipe_2d_v2', 172.7, _women),
            'views': <String, dynamic>{
              'front_url': 'https://cdn/front.jpg',
              'side_url': '',
              'back_url': 'https://cdn/back.jpg',
              'model_url': 'https://cdn/body.glb',
            },
          },
        ]),
      );
      final body = await BodyRepositoryApi(
        Dio()..httpClientAdapter = adapter,
      ).currentBody();
      expect(body?.renders.front, 'https://cdn/front.jpg');
      expect(body?.renders.side, isNull);
      expect(body?.renders.back, 'https://cdn/back.jpg');
      expect(body?.modelUrl, 'https://cdn/body.glb');
      expect(body?.hasViews, isTrue);
    });

    test('GETs /api/v1/me/body: a fitted model, or null without one', () async {
      final ready = _StubAdapter(<String, dynamic>{
        'status': 'ready',
        'model_url': 'https://cdn/fitted.glb',
        'key': 'k1',
      });
      final model = await BodyRepositoryApi(
        Dio()..httpClientAdapter = ready,
      ).body3d();
      expect(ready.last?.path, '/api/v1/me/body');
      expect(model?.url, 'https://cdn/fitted.glb');
      expect(model?.key, 'k1');
      final none = await BodyRepositoryApi(
        Dio()
          ..httpClientAdapter = _StubAdapter(<String, dynamic>{
            'status': 'no_measurements',
          }),
      ).body3d();
      expect(none, isNull);
    });

    test('the fitted model draws the body the sessions measure', () async {
      final adapter = _PathAdapter(<String, Map<String, dynamic>>{
        '/api/v1/me/body': <String, dynamic>{
          'status': 'ready',
          'model_url': 'https://cdn/fitted.glb',
          'key': 'k1',
        },
        '/api/v1/me/sessions': page(<Map<String, dynamic>>[
          wire('complete', 'mediapipe_2d_v2', 172.7, _women),
        ]),
      });
      final body = await BodyRepositoryApi(
        Dio()..httpClientAdapter = adapter,
      ).currentBody();
      expect(body?.modelUrl, 'https://cdn/fitted.glb');
    });

    test('an empty vault is a null body', () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter(page(<Map<String, dynamic>>[]));
      expect(await BodyRepositoryApi(dio).currentBody(), isNull);
    });
  });

  test(
    'the body read carries the sex and the look, neutral before either',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://x'))
        ..httpClientAdapter = _StubAdapter(<String, dynamic>{
          'status': 'ready',
          'model_url': 'https://x/b.glb',
          'key': 'k',
          'sex': 'men',
          'look': <String, dynamic>{
            'hair': 'fade',
            'hair_colour': 'brown',
            'skin_tone': 'deep',
            'skin_tone_chosen': true,
          },
        });
      final model = await BodyRepositoryApi(dio).body3d();
      expect(model!.sex, 'men');
      expect(model.look.hair, 'fade');
      expect(model.look.skinTone, 'deep');
      expect(model.look.skinToneChosen, isTrue);
      dio.httpClientAdapter = _StubAdapter(<String, dynamic>{
        'status': 'ready',
        'model_url': 'https://x/b.glb',
        'key': 'k',
      });
      final bare = await BodyRepositoryApi(dio).body3d();
      expect(bare!.sex, 'neutral');
      expect(bare.look, BodyLook.neutral);
    },
  );

  test(
    'a tone read from the shopper photo is the body tone, not a chosen one',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://x'))
        ..httpClientAdapter = _StubAdapter(<String, dynamic>{
          'status': 'ready',
          'model_url': 'https://x/b.glb',
          'key': 'k',
          'sex': 'women',
          'look': <String, dynamic>{
            'hair': 'bob',
            'hair_colour': 'black',
            'skin_tone': 'very_deep',
            'skin_tone_chosen': false,
            'skin_tone_source': 'photo',
          },
        });
      final model = await BodyRepositoryApi(dio).body3d();
      // The photo's tone is what the body wears; the picker still asks once.
      expect(model!.look.skinTone, 'very_deep');
      expect(model.look.skinToneChosen, isFalse);
    },
  );

  group('a body still building', () {
    const building = <String, dynamic>{'status': 'building', 'key': 'k'};
    const ready = <String, dynamic>{
      'status': 'ready',
      'model_url': 'https://x/b.glb',
      'key': 'k',
    };

    test('is asked for again with a growing pause until it is ready', () async {
      final adapter = _SequenceAdapter(<Map<String, dynamic>>[
        building,
        building,
        ready,
      ]);
      final dio = Dio(BaseOptions(baseUrl: 'http://x'))
        ..httpClientAdapter = adapter;
      final pauses = <int>[];
      final states = <bool>[];
      final model = await BodyRepositoryApi(
        dio,
        pause: (attempt) async => pauses.add(attempt),
        onBuilding: ({required building}) => states.add(building),
      ).body3d();
      expect(model!.url, 'https://x/b.glb');
      expect(pauses, <int>[0, 1]);
      expect(states.first, isTrue);
      expect(states.last, isFalse);
    });

    test('a failed build throws its reason', () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://x'))
        ..httpClientAdapter = _SequenceAdapter(<Map<String, dynamic>>[
          building,
          <String, dynamic>{'status': 'failed', 'reason': 'unavailable'},
        ]);
      await expectLater(
        BodyRepositoryApi(dio, pause: (_) async {}).body3d(),
        throwsA(
          isA<BodyBuildFailed>().having(
            (e) => e.reason,
            'reason',
            'unavailable',
          ),
        ),
      );
    });
  });

  test('a look is saved with only the fields that changed', () async {
    final adapter = _StubAdapter(<String, dynamic>{
      'hair': 'locs',
      'hair_colour': 'black',
      'skin_tone': 'medium',
      'skin_tone_chosen': false,
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://x'))
      ..httpClientAdapter = adapter;
    final saved = await BodyLookRepositoryApi(dio).save(
      const BodyLookChange(hair: 'locs'),
    );
    expect(adapter.last!.method, 'PUT');
    expect(adapter.last!.path, '/api/v1/me/body/look');
    expect(adapter.last!.data, <String, String>{'hair': 'locs'});
    expect(saved.hair, 'locs');
  });

  test('the look is read in one ask, even while the body builds', () async {
    final adapter = _StubAdapter(<String, dynamic>{
      'status': 'building',
      'look': <String, dynamic>{
        'hair': 'braids',
        'hair_colour': 'brown',
        'skin_tone': 'medium',
        'skin_tone_chosen': false,
      },
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://x'))
      ..httpClientAdapter = adapter;
    final look = await BodyLookRepositoryApi(dio).load();
    expect(adapter.last!.method, 'GET');
    expect(adapter.last!.path, '/api/v1/me/body');
    expect(look.hair, 'braids');
    expect(look.skinToneChosen, isFalse);
  });
}
