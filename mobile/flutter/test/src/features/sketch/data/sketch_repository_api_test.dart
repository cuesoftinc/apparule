import 'dart:convert';

import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/sketch/data/sketch_repository.dart';
import 'package:apparule/src/features/sketch/data/sketch_repository_api.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/stub_dio.dart';

void main() {
  late StubAdapter adapter;
  late Dio dio;
  late Object listBody;

  setUp(() {
    listBody = <String, Object?>{
      'items': <Object?>[
        <String, Object?>{
          'id': 's-1',
          'title': 'Wrap Dress',
          'status': 'ready',
          'preview_url': 'https://cdn.example/s1.png',
          'glb_url': 'https://cdn.example/s1.glb',
          'base_colour': '#d9a7a8',
        },
        <String, Object?>{
          'id': 's-2',
          'title': 'Gown',
          'status': 'processing',
          'preview_url': null,
          'glb_url': null,
          'base_colour': null,
        },
      ],
    };
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    adapter = StubAdapter((options, body) {
      switch ((options.method, options.path)) {
        case ('POST', '/api/v1/media/tickets'):
          return stubJson(200, <String, Object?>{
            'id': 'batch-1',
            'upload': <String, Object?>{
              'url': 'https://upload.example/up',
              'ticket': 't-1',
              'fields': <Object?>['images'],
            },
          });
        case ('POST', 'https://upload.example/up'):
          return stubJson(200, <String, Object?>{});
        case ('GET', '/api/v1/media/batches/batch-1'):
          return stubJson(200, <String, Object?>{
            'status': 'ready',
            'items': <Object?>[
              <String, Object?>{'id': 'media-9'},
            ],
          });
        case ('POST', '/api/v1/designer/garment-sketches'):
          return stubJson(201, <String, Object?>{
            'id': 's-3',
            'title': 'Wrap Dress',
            'status': 'queued',
          });
        case ('GET', '/api/v1/designer/garment-sketches'):
          return stubJson(200, listBody);
        case ('POST', '/api/v1/posts/p-1/garment-3d'):
          return stubJson(200, <String, Object?>{});
      }
      return stubJson(404, <String, Object?>{
        'error': <String, Object?>{'code': 'not_found', 'message': 'None'},
      });
    });
    dio.httpClientAdapter = adapter;
  });

  SketchRepositoryApi repo() => SketchRepositoryApi(
    dio,
    uploader: MediaUploader(
      dio,
      pollEvery: Duration.zero,
      uploadDio: dio,
    ),
  );

  test('creating uploads the image as kind sketch, then asks for 3D', () async {
    final sketch = await repo().create(
      image: SketchPng(<int>[1, 2, 3]),
      title: 'Wrap Dress',
      wearerHint: 'female',
    );

    final ticket = adapter.requests.firstWhere(
      (r) => r.options.path == '/api/v1/media/tickets',
    );
    expect(jsonDecode(ticket.body), <String, Object?>{
      'kind': 'sketch',
      'count': 1,
    });
    final create = adapter.requests.firstWhere(
      (r) => r.options.path == '/api/v1/designer/garment-sketches',
    );
    expect(jsonDecode(create.body), <String, Object?>{
      'image_key': 'media-9',
      'title': 'Wrap Dress',
      'wearer_hint': 'female',
    });
    expect(sketch.id, 's-3');
    expect(sketch.status, Garment3dStatus.queued);
  });

  test('no wearer hint sends none', () async {
    await repo().create(image: SketchPng(<int>[1]), title: 'Gown');
    final create = adapter.requests.firstWhere(
      (r) => r.options.path == '/api/v1/designer/garment-sketches',
    );
    expect(
      (jsonDecode(create.body) as Map).containsKey('wearer_hint'),
      isFalse,
    );
  });

  test('lists the sketches with their status', () async {
    final sketches = await repo().list();
    expect(sketches.map((s) => s.status), <Garment3dStatus>[
      Garment3dStatus.ready,
      Garment3dStatus.processing,
    ]);
    expect(sketches.first.isReady, isTrue);
    expect(sketches.first.glbUrl, 'https://cdn.example/s1.glb');
    expect(sketches.first.baseColour, '#d9a7a8');
    expect(sketches.last.isPending, isTrue);
    expect(sketches.last.glbUrl, isNull);
  });

  test('a bare list reads the same', () async {
    listBody = <Object?>[
      <String, Object?>{'id': 's-9', 'title': 'Top', 'status': 'failed'},
    ];
    final sketches = await repo().list();
    expect(sketches.single.status, Garment3dStatus.failed);
  });

  test('attaching posts the sketch id to the post', () async {
    await repo().attachToPost(postId: 'p-1', sketchId: 's-1');
    final post = adapter.requests.single;
    expect(post.options.path, '/api/v1/posts/p-1/garment-3d');
    expect(jsonDecode(post.body), <String, Object?>{'sketch_id': 's-1'});
  });

  test('SketchPng sends its bytes as a PNG', () async {
    final png = SketchPng(<int>[9, 8]);
    expect(await png.bytes(), <int>[9, 8]);
    expect(png.mimeType, 'image/png');
    expect(png.filename, 'sketch.png');
  });
}
