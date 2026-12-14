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
    expect(inner, isA<FallbackImage>());
    final fallback = inner as FallbackImage;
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
}
