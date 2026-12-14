import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a slot decodes at its width times the pixel ratio, never past the '
      'screen or the master', () {
    expect(decodeWidthFor(96, pixelRatio: 3, screenWidth: 1179), 288);
    expect(decodeWidthFor(600, pixelRatio: 3, screenWidth: 1179), 1179);
    expect(
      decodeWidthFor(ImageWidth.screen, pixelRatio: 2, screenWidth: 2732),
      2048,
    );
  });

  test('the narrowest rung that covers the slot, else the master', () {
    const rungs = [
      PictureRung(width: 320, url: 'a'),
      PictureRung(width: 640, url: 'b'),
      PictureRung(width: 1080, url: 'c'),
    ];
    expect(rungCovering(rungs, 288)?.url, 'a');
    expect(rungCovering(rungs, 720)?.url, 'c');
    expect(rungCovering(rungs, 1179), isNull);
  });

  test('the API ladder parses narrowest first and skips junk', () {
    final rungs = pictureRungsFromJson(<dynamic>[
      {'width': 1080, 'height': 1350, 'url': 'c'},
      {'width': 320, 'height': 400, 'url': 'a'},
      {'width': 'x'},
    ]);
    expect(rungs.map((r) => r.width), [320, 1080]);
    expect(pictureRungsFromJson(null), isEmpty);
  });

  test('a remote post picture is resized, loads a rung, keeps the master '
      'behind it, and caches under the unsigned link', () {
    final provider = seedMediaImage(
      'https://storage.googleapis.com/b/0.jpg?X-Goog-Signature=1',
      width: ImageWidth.tile,
      rungs: const [
        PictureRung(
          width: 1080,
          url:
              'https://storage.googleapis.com/b/0.w1080.webp?X-Goog-Signature=2',
        ),
      ],
    );
    expect(provider, isA<ResizeImage>());
    final inner = (provider as ResizeImage).imageProvider;
    expect(inner, isA<FallbackImage<CachedNetworkImageProvider>>());
    final fallback = inner as FallbackImage<CachedNetworkImageProvider>;
    expect(
      fallback.primary.cacheKey,
      'https://storage.googleapis.com/b/0.w1080.webp',
    );
    expect(
      fallback.fallback.cacheKey,
      'https://storage.googleapis.com/b/0.jpg',
    );
  });

  test('a picture with no ladder loads the master, decoded at its slot', () {
    final provider = seedMediaImage(
      'https://video.apparule.com/a/0.jpg?URLPrefix=x&Signature=y',
      width: ImageWidth.avatar,
    );
    final inner = (provider as ResizeImage).imageProvider;
    expect(inner, isA<CachedNetworkImageProvider>());
    expect(
      (inner as CachedNetworkImageProvider).cacheKey,
      'https://video.apparule.com/a/0.jpg',
    );
  });

  group('a copy that does not load', () {
    // 2x1 and 3x1 PNGs: which one decoded tells which provider won.
    final copy = MemoryImage(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAADU'
        'lEQVR4nGP4z8AARAAI/gH/xp559wAAAABJRU5ErkJggg==',
      ),
    );
    final master = MemoryImage(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAMAAAABCAIAAACUgoPjAAAADU'
        'lEQVR4nGP4z8AAQQAR+AL+4+XvtgAAAABJRU5ErkJggg==',
      ),
    );
    // Bytes no codec reads: what a 404 page or a missing copy comes to.
    final broken = MemoryImage(Uint8List.fromList(utf8.encode('Not Found')));

    Future<Object> load(ImageProvider<Object> provider) {
      final done = Completer<Object>();
      provider
          .resolve(ImageConfiguration.empty)
          .addListener(
            ImageStreamListener(
              (image, _) => done.complete(image.image.width),
              onError: (error, _) => done.complete(error),
            ),
          );
      return done.future;
    }

    testWidgets('falls back to the master', (tester) async {
      final width = await tester.runAsync(
        () => load(FallbackImage<MemoryImage>(broken, master)),
      );
      expect(width, 3);
    });

    testWidgets('a copy that loads is used, not the master', (tester) async {
      final width = await tester.runAsync(
        () => load(FallbackImage<MemoryImage>(copy, master)),
      );
      expect(width, 2);
    });

    testWidgets('a master that fails too reports the error', (tester) async {
      final result = await tester.runAsync(
        () => load(FallbackImage<MemoryImage>(broken, broken)),
      );
      expect(result, isNot(isA<int>()));
    });
  });
}
