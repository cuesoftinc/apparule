import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:apparule/src/core/ui/avatar_cropper.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

/// A [width] x [height] picture: the left half red, the right half blue.
Future<ui.Image> _halves(WidgetTester tester, int width, int height) async =>
    (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..drawRect(
          Rect.fromLTWH(0, 0, width / 2, height.toDouble()),
          Paint()..color = const Color(0xFFFF0000),
        )
        ..drawRect(
          Rect.fromLTWH(width / 2, 0, width / 2, height.toDouble()),
          Paint()..color = const Color(0xFF0000FF),
        );
      return recorder.endRecording().toImage(width, height);
    }))!;

Future<Uint8List> _png(WidgetTester tester, ui.Image image) async =>
    (await tester.runAsync(() async {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    }))!;

Future<AvatarCropController> _loaded(
  WidgetTester tester,
  int width,
  int height,
) async {
  final controller = AvatarCropController();
  addTearDown(controller.dispose);
  controller.showImage(ImageInfo(image: await _halves(tester, width, height)));
  return controller;
}

/// The written JPEG opened again: its side and its pixels.
Future<({int width, int height, ByteData rgba})> _open(
  WidgetTester tester,
  Uint8List jpeg,
) async => (await tester.runAsync(() async {
  final codec = await ui.instantiateImageCodec(jpeg);
  final image = (await codec.getNextFrame()).image;
  final data = (await image.toByteData())!;
  final opened = (width: image.width, height: image.height, rgba: data);
  image.dispose();
  codec.dispose();
  return opened;
}))!;

({int r, int g, int b}) _pixel(
  ({int width, int height, ByteData rgba}) picture,
  int x,
  int y,
) {
  final at = (y * picture.width + x) * 4;
  return (
    r: picture.rgba.getUint8(at),
    g: picture.rgba.getUint8(at + 1),
    b: picture.rgba.getUint8(at + 2),
  );
}

bool _isRed(({int r, int g, int b}) c) => c.r > 200 && c.b < 70;
bool _isBlue(({int r, int g, int b}) c) => c.b > 200 && c.r < 70;

void main() {
  group('AvatarCrop', () {
    test('takes the largest centred square of the picture', () {
      const crop = AvatarCrop(imageWidth: 400, imageHeight: 200);

      expect(crop.source, const Rect.fromLTRB(100, 0, 300, 200));
    });

    test('zooming halves the square; moving stays inside the picture', () {
      const crop = AvatarCrop(imageWidth: 400, imageHeight: 200);
      final zoomed = crop.zoomed(2, window: 200);

      expect(zoomed.source.width, 100);
      expect(zoomed.source.height, 100);
      // Dragging the picture far to the right shows its left edge, no more.
      final moved = zoomed.panned(const Offset(5000, 5000), window: 200);
      expect(moved.source.left, 0);
      expect(moved.source.top, 0);
      final back = zoomed.panned(const Offset(-5000, -5000), window: 200);
      expect(back.source.right, 400);
      expect(back.source.bottom, 200);
    });

    test('the point under the fingers stays under them while zooming', () {
      const crop = AvatarCrop(imageWidth: 400, imageHeight: 200);
      const around = Offset(40, -30);
      const window = 200.0;
      Offset under(AvatarCrop c) => c.focus + around / (window / c.side);

      final zoomed = crop.zoomed(2, window: window, around: around);

      expect(under(zoomed).dx, closeTo(under(crop).dx, 0.001));
      expect(under(zoomed).dy, closeTo(under(crop).dy, 0.001));
    });

    test('zoom stays between the whole picture and the most it allows', () {
      const crop = AvatarCrop(imageWidth: 400, imageHeight: 400);

      expect(crop.zoomed(0.1, window: 100).zoom, 1);
      expect(crop.zoomed(100, window: 100).zoom, AvatarCrop.maxZoom);
    });

    test('the file is 1024 at most and never more than the pixels taken', () {
      const big = AvatarCrop(imageWidth: 4000, imageHeight: 3000);
      const small = AvatarCrop(imageWidth: 600, imageHeight: 500);

      expect(big.outputSide(), 1024);
      expect(small.outputSide(), 500);
      expect(small.zoomed(2, window: 300).outputSide(), 250);
      expect(big.zoomed(6, window: 300).outputSide(), 500);
    });
  });

  group('the written photo', () {
    testWidgets('is a square JPEG as large as the picture takes, no more', (
      tester,
    ) async {
      final controller = await _loaded(tester, 200, 100);

      final jpeg = (await tester.runAsync(controller.renderJpeg))!;
      final photo = await _open(tester, jpeg);

      expect(jpeg.sublist(0, 2), <int>[0xFF, 0xD8]);
      expect(photo.width, 100);
      expect(photo.height, 100);
      // The centred square holds the red half and the blue half.
      expect(_isRed(_pixel(photo, 10, 50)), isTrue);
      expect(_isBlue(_pixel(photo, 90, 50)), isTrue);
    });

    testWidgets('is never larger than 1024, whatever the picture', (
      tester,
    ) async {
      final controller = await _loaded(tester, 3000, 2000);

      final photo = await _open(
        tester,
        (await tester.runAsync(controller.renderJpeg))!,
      );

      expect(photo.width, 1024);
      expect(photo.height, 1024);
    });

    testWidgets('follows the zoom and the move the person made', (
      tester,
    ) async {
      final controller = await _loaded(tester, 200, 100);

      controller.zoom(2, window: 300);
      final centred = await _open(
        tester,
        (await tester.runAsync(controller.renderJpeg))!,
      );
      expect(centred.width, 50);
      expect(_isRed(_pixel(centred, 5, 25)), isTrue);
      expect(_isBlue(_pixel(centred, 45, 25)), isTrue);

      // Dragged right: the left part of the picture comes under the window,
      // which is red all through.
      controller.pan(const Offset(900, 0), window: 300);
      final moved = await _open(
        tester,
        (await tester.runAsync(controller.renderJpeg))!,
      );
      expect(moved.width, 50);
      expect(_isRed(_pixel(moved, 5, 25)), isTrue);
      expect(_isRed(_pixel(moved, 45, 25)), isTrue);
    });

    testWidgets('is written to a file of its own, and discard removes it', (
      tester,
    ) async {
      final controller = await _loaded(tester, 100, 100);

      final path = (await tester.runAsync(controller.renderToFile))!;
      final file = File(path);

      expect(file.existsSync(), isTrue);
      expect(path, endsWith('.jpg'));
      expect(file.readAsBytesSync().sublist(0, 2), <int>[0xFF, 0xD8]);

      await tester.runAsync(() => AvatarCropController.discard(path));
      expect(file.existsSync(), isFalse);
      expect(file.parent.existsSync(), isFalse);
    });

    testWidgets('a controller with no picture has nothing to write', (
      tester,
    ) async {
      final controller = AvatarCropController();
      addTearDown(controller.dispose);

      expect(controller.renderJpeg(), throwsStateError);
    });
  });

  group('AvatarCropper', () {
    Future<AvatarCropController> pumpCropper(
      WidgetTester tester, {
      Brightness brightness = Brightness.light,
    }) async {
      final png = await _png(tester, await _halves(tester, 200, 100));
      final controller = AvatarCropController();
      addTearDown(controller.dispose);
      await pumpComponent(
        tester,
        SizedBox.square(
          dimension: 300,
          child: AvatarCropper(image: MemoryImage(png), controller: controller),
        ),
        brightness: brightness,
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      return controller;
    }

    testWidgets('loads the picture into the controller and shows the '
        'whole square', (tester) async {
      final controller = await pumpCropper(tester);

      expect(controller.isReady, isTrue);
      expect(controller.crop!.zoom, 1);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('a drag moves the picture under the window', (tester) async {
      final controller = await pumpCropper(tester);
      // Zoomed in, so there is room to move.
      controller.zoom(2, window: 300);
      final before = controller.crop!.focus;

      await tester.drag(find.byType(AvatarCropper), const Offset(60, 0));
      await tester.pump();

      expect(controller.crop!.focus.dx, lessThan(before.dx));
    });

    testWidgets('a pinch zooms, and the wheel zooms', (tester) async {
      final controller = await pumpCropper(tester);
      final centre = tester.getCenter(find.byType(AvatarCropper));

      final a = await tester.startGesture(centre - const Offset(20, 0));
      final b = await tester.startGesture(centre + const Offset(20, 0));
      await a.moveBy(const Offset(-30, 0));
      await b.moveBy(const Offset(30, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pump();
      final pinched = controller.crop!.zoom;
      expect(pinched, greaterThan(1.5));

      final mouse = TestPointer(90, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(mouse.hover(centre));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
      await tester.pump();
      expect(controller.crop!.zoom, lessThan(pinched));
    });

    testWidgets('the keys move and zoom it when it has focus', (tester) async {
      final controller = await pumpCropper(tester);
      controller.zoom(2, window: 300);
      Focus.of(
        tester.element(find.byType(GestureDetector).first),
      ).requestFocus();
      await tester.pump();
      final start = controller.crop!;

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controller.crop!.focus.dx, greaterThan(start.focus.dx));

      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      expect(controller.crop!.zoom, greaterThan(start.zoom));
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pump();
      expect(controller.crop!.zoom, closeTo(start.zoom, 0.001));
    });

    testWidgets('names itself and offers zoom to a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpCropper(tester);

      expect(find.bySemanticsLabel('Photo crop area'), findsOneWidget);
      final data = tester.getSemantics(
        find.bySemanticsLabel('Photo crop area'),
      );
      expect(data.getSemanticsData().customSemanticsActionIds, hasLength(2));
      handle.dispose();
    });

    testWidgets('a picture that cannot be opened says so', (tester) async {
      final controller = AvatarCropController();
      addTearDown(controller.dispose);
      await pumpComponent(
        tester,
        SizedBox.square(
          dimension: 300,
          child: AvatarCropper(
            image: MemoryImage(Uint8List.fromList(<int>[1, 2, 3])),
            controller: controller,
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();

      expect(controller.failed, isTrue);
      expect(controller.isReady, isFalse);
      expect(find.text('Couldn’t open this photo. Choose another.'), findsOne);
    });
  });

  group('AvatarCropPage', () {
    Future<ValueNotifier<String?>> openPage(
      WidgetTester tester, {
      Brightness brightness = Brightness.light,
    }) async {
      final png = await _png(tester, await _halves(tester, 200, 100));
      final result = ValueNotifier<String?>('not closed');
      addTearDown(result.dispose);
      await pumpComponent(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result.value = await AvatarCropPage.show(
                context,
                image: MemoryImage(png),
              );
            },
            child: const Text('open'),
          ),
        ),
        brightness: brightness,
        size: const Size(400, 800),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      return result;
    }

    testWidgets('has Cancel and Choose either side of Move and Scale', (
      tester,
    ) async {
      await openPage(tester);

      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Move and Scale'), findsOneWidget);
      expect(find.text('Choose'), findsOneWidget);
      expect(find.text('Drag to move and pinch to zoom.'), findsOneWidget);
    });

    testWidgets('Cancel closes it with no file', (tester) async {
      final result = await openPage(tester);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(result.value, isNull);
      expect(find.text('Move and Scale'), findsNothing);
    });

    testWidgets('Choose closes it with the path of the square JPEG', (
      tester,
    ) async {
      final result = await openPage(tester);

      await tester.tap(find.text('Choose'));
      for (
        var i = 0;
        i < 40 && find.text('Move and Scale').evaluate().isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();

      final path = result.value!;
      addTearDown(() => AvatarCropController.discard(path));
      final photo = await _open(tester, File(path).readAsBytesSync());
      expect(photo.width, photo.height);
      expect(photo.width, 100);
      expect(find.text('Move and Scale'), findsNothing);
    });
  });
}
