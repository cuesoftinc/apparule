import 'dart:typed_data';

import 'package:apparule/src/features/measurements/data/light_meter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LightGate', () {
    test('uses the segmentation service lower bound', () {
      expect(kDarkBelowLuma, 40);
      expect(kBrightFromLuma, greaterThan(kDarkBelowLuma));
    });

    test('goes dark after two dark samples, not one', () {
      final gate = LightGate();
      expect(gate.update(20), isFalse);
      expect(gate.update(20), isTrue);
    });

    test('a single dark blip between bright samples never flips it', () {
      final gate = LightGate()..update(100);
      expect(gate.update(10), isFalse);
      expect(gate.update(100), isFalse);
      expect(gate.update(10), isFalse);
    });

    test('hysteresis: stays dark between 40 and 48, leaves from 48', () {
      final gate = LightGate()
        ..update(10)
        ..update(10);
      expect(gate.dark, isTrue);
      for (var i = 0; i < 6; i++) {
        expect(gate.update(44), isTrue);
      }
      expect(gate.update(48), isTrue);
      expect(gate.update(48), isFalse);
    });

    test('a reading on the line does not flicker once bright', () {
      final gate = LightGate();
      for (var i = 0; i < 6; i++) {
        expect(gate.update(44), isFalse);
      }
    });

    test('reset clears the dark state', () {
      final gate = LightGate()
        ..update(10)
        ..update(10)
        ..reset();
      expect(gate.dark, isFalse);
    });
  });

  group('estimateLuma', () {
    Uint8List plane(int value, {int width = 40, int height = 40}) =>
        Uint8List.fromList(List<int>.filled(width * height, value));

    test('reads a Y plane', () {
      final luma = estimateLuma(
        bytes: plane(30),
        width: 40,
        height: 40,
        rowStride: 40,
        pixelStride: 1,
      );
      expect(luma, 30);
    });

    test('honours a row stride wider than the image', () {
      final luma = estimateLuma(
        bytes: plane(200, width: 48),
        width: 40,
        height: 40,
        rowStride: 48,
        pixelStride: 1,
      );
      expect(luma, 200);
    });

    test('weights BGRA like a grayscale', () {
      final bytes = Uint8List(40 * 40 * 4);
      for (var i = 0; i < bytes.length; i += 4) {
        bytes.setAll(i, <int>[0, 0, 255, 255]); // pure red
      }
      final luma = estimateLuma(
        bytes: bytes,
        width: 40,
        height: 40,
        rowStride: 160,
        pixelStride: 4,
        bgra: true,
      );
      expect(luma, closeTo(76.245, 0.01));
    });

    test('judges the middle, not a dark border', () {
      final bytes = plane(0);
      for (var y = 7; y < 33; y++) {
        for (var x = 7; x < 33; x++) {
          bytes[y * 40 + x] = 180;
        }
      }
      final luma = estimateLuma(
        bytes: bytes,
        width: 40,
        height: 40,
        rowStride: 40,
        pixelStride: 1,
      );
      expect(luma, 180);
    });
  });
}
