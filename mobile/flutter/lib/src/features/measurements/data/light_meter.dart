import 'dart:typed_data';

/// A camera that reports how bright its view is.
abstract interface class LightMeter {
  /// Mean luma (0 to 255) of the middle of the view, about four a second
  /// while there are listeners.
  Stream<double> get lightLevels;

  /// True while the camera has yet to deliver a frame to measure: until its
  /// first reading the view is not called ready and no timer runs.
  bool get awaitsFirstReading;
}

/// The segmentation service refuses a person whose mean luma is under 40
/// (`min_luma`, api/segmentation/app/config.py); the viewfinder uses the same
/// number so the shutter never takes a photo the service would refuse.
const double kDarkBelowLuma = 40;

/// Leaving the dark takes 20 percent more light than entering it, so a scene
/// sitting on the line does not flicker.
const double kBrightFromLuma = 48;

/// Consecutive samples (half a second) before the state flips.
const int kLightConfirmSamples = 2;

/// Mean luma of the middle 60 percent of a frame, sampled on a sparse grid.
/// [pixelStride] is 1 for a YUV Y plane and 4 for BGRA, where the luma is
/// weighted from the three colour bytes.
double estimateLuma({
  required Uint8List bytes,
  required int width,
  required int height,
  required int rowStride,
  required int pixelStride,
  bool bgra = false,
  int grid = 24,
}) {
  var sum = 0.0;
  var count = 0;
  for (var gy = 0; gy < grid; gy++) {
    final y = ((0.2 + 0.6 * (gy + 0.5) / grid) * height).floor();
    for (var gx = 0; gx < grid; gx++) {
      final x = ((0.2 + 0.6 * (gx + 0.5) / grid) * width).floor();
      final i = y * rowStride + x * pixelStride;
      if (i + (bgra ? 2 : 0) >= bytes.length) continue;
      sum += bgra
          ? 0.114 * bytes[i] + 0.587 * bytes[i + 1] + 0.299 * bytes[i + 2]
          : bytes[i];
      count++;
    }
  }
  return count == 0 ? 255 : sum / count;
}

/// Turns luma samples into a steady dark / not dark answer.
class LightGate {
  bool _dark = false;
  int _against = 0;

  bool get dark => _dark;

  /// Feeds one sample and returns whether the view is dark now.
  bool update(double luma) {
    final flips = _dark ? luma >= kBrightFromLuma : luma < kDarkBelowLuma;
    if (!flips) {
      _against = 0;
      return _dark;
    }
    if (++_against >= kLightConfirmSamples) {
      _dark = !_dark;
      _against = 0;
    }
    return _dark;
  }

  void reset() {
    _dark = false;
    _against = 0;
  }
}
