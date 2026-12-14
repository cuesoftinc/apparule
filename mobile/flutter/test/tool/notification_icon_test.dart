import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// An Android push draws its small icon from the manifest's
/// default_notification_icon; without it the system falls back to the
/// launcher tile, a solid square in the status bar. This pins the icon and
/// its tint in the main manifest, the drawable in every density (or as a
/// vector), and that each PNG is white with alpha only, as Android requires.
void main() {
  const res = 'android/app/src/main/res';
  const densities = <String, int>{
    'mdpi': 24,
    'hdpi': 36,
    'xhdpi': 48,
    'xxhdpi': 72,
    'xxxhdpi': 96,
  };

  String manifest() => File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync().replaceAll(RegExp('<!--.*?-->', dotAll: true), '');

  /// The resource a firebase messaging meta-data entry points at, or null.
  String? metaResource(String key) {
    final entry = RegExp(
      r'<meta-data\s+android:name="com\.google\.firebase\.messaging\.'
      '$key'
      r'"\s+android:resource="@(\w+/\w+)"\s*/>',
    ).firstMatch(manifest());
    return entry?.group(1);
  }

  test('the manifest names the push small icon and its colour', () {
    expect(metaResource('default_notification_icon'), startsWith('drawable/'));
    expect(metaResource('default_notification_color'), startsWith('color/'));
  });

  test('the small icon exists in every density, or as a vector', () {
    final name = metaResource('default_notification_icon')!.split('/').last;
    final vector = File('$res/drawable/$name.xml').existsSync();
    final missing = <String>[
      for (final d in densities.keys)
        if (!File('$res/drawable-$d/$name.png').existsSync()) d,
    ];
    expect(
      vector || missing.isEmpty,
      isTrue,
      reason: '$name missing in ${missing.join(', ')} and no vector',
    );
  });

  test('every small icon PNG is white with alpha only, at 24 dp', () {
    final name = metaResource('default_notification_icon')!.split('/').last;
    for (final MapEntry(key: d, value: px) in densities.entries) {
      final file = File('$res/drawable-$d/$name.png');
      if (!file.existsSync()) continue;
      final png = _decodePng(file.readAsBytesSync());
      expect((png.width, png.height), (px, px), reason: '$d size');
      var ink = 0;
      var clear = 0;
      var coloured = 0;
      for (var i = 0; i < png.rgba.length; i += 4) {
        final a = png.rgba[i + 3];
        if (a == 0) {
          clear += 1;
          continue;
        }
        ink += 1;
        if (png.rgba[i] != 255 ||
            png.rgba[i + 1] != 255 ||
            png.rgba[i + 2] != 255) {
          coloured += 1;
        }
      }
      expect(coloured, 0, reason: '$d has $coloured non-white pixels');
      expect(ink, greaterThan(0), reason: '$d has no ink');
      expect(clear, greaterThan(0), reason: '$d is a solid tile');
      expect(ink, lessThan(px * px * 0.6), reason: '$d is mostly ink');
    }
  });

  test('the small icon colour is defined and is the accent token', () {
    final name = metaResource('default_notification_color')!.split('/').last;
    final values = Directory('$res/values')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.xml'))
        .map((f) => f.readAsStringSync())
        .join('\n');
    final colour = RegExp(
      '<color name="$name">(#[0-9A-Fa-f]{6,8})</color>',
    ).firstMatch(values)?.group(1);
    expect(colour, isNotNull, reason: '@color/$name is not in $res/values');
    final tokens =
        jsonDecode(
              File('design/tokens/apparule.tokens.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final accent = _find(tokens, 'accent-default')! as Map<String, dynamic>;
    expect(colour!.toUpperCase(), (accent['light'] as String).toUpperCase());
  });
}

Object? _find(Object? node, String key) {
  if (node is Map<String, dynamic>) {
    if (node.containsKey(key)) return node[key];
    for (final v in node.values) {
      final hit = _find(v, key);
      if (hit != null) return hit;
    }
  }
  return null;
}

/// A minimal decoder for the 8-bit, non-interlaced PNGs the brand generator
/// writes (RGBA or grey with alpha), exact to the byte. A PNG without an
/// alpha channel cannot be a small icon, so it fails here.
({int width, int height, Uint8List rgba}) _decodePng(Uint8List bytes) {
  final view = ByteData.sublistView(bytes);
  const signature = [137, 80, 78, 71, 13, 10, 26, 10];
  for (var i = 0; i < 8; i++) {
    if (bytes[i] != signature[i]) throw const FormatException('not a PNG');
  }
  var width = 0;
  var height = 0;
  var channels = 0;
  final idat = BytesBuilder(copy: false);
  for (var at = 8; at < bytes.length;) {
    final length = view.getUint32(at);
    final type = ascii.decode(bytes.sublist(at + 4, at + 8));
    final data = Uint8List.sublistView(bytes, at + 8, at + 8 + length);
    if (type == 'IHDR') {
      width = view.getUint32(at + 8);
      height = view.getUint32(at + 12);
      final depth = data[8];
      final colourType = data[9];
      final interlace = data[12];
      if (depth != 8 || interlace != 0) {
        throw FormatException('depth $depth, interlace $interlace');
      }
      channels = switch (colourType) {
        6 => 4,
        4 => 2,
        _ => throw FormatException('colour type $colourType has no alpha'),
      };
    } else if (type == 'IDAT') {
      idat.add(data);
    } else if (type == 'IEND') {
      break;
    }
    at += 12 + length;
  }
  final raw = Uint8List.fromList(zlib.decode(idat.takeBytes()));
  final stride = width * channels;
  final out = Uint8List(height * stride);
  for (var y = 0; y < height; y++) {
    final filter = raw[y * (stride + 1)];
    final src = y * (stride + 1) + 1;
    for (var x = 0; x < stride; x++) {
      final a = x >= channels ? out[y * stride + x - channels] : 0;
      final b = y > 0 ? out[(y - 1) * stride + x] : 0;
      final c = x >= channels && y > 0
          ? out[(y - 1) * stride + x - channels]
          : 0;
      final p = a + b - c;
      final pa = (p - a).abs();
      final pb = (p - b).abs();
      final pc = (p - c).abs();
      final predictor = switch (filter) {
        0 => 0,
        1 => a,
        2 => b,
        3 => (a + b) >> 1,
        4 => pa <= pb && pa <= pc ? a : (pb <= pc ? b : c),
        _ => throw FormatException('filter $filter'),
      };
      out[y * stride + x] = (raw[src + x] + predictor) & 0xFF;
    }
  }
  if (channels == 4) return (width: width, height: height, rgba: out);
  final rgba = Uint8List(width * height * 4);
  for (var i = 0; i < width * height; i++) {
    rgba
      ..[i * 4] = out[i * 2]
      ..[i * 4 + 1] = out[i * 2]
      ..[i * 4 + 2] = out[i * 2]
      ..[i * 4 + 3] = out[i * 2 + 1];
  }
  return (width: width, height: height, rgba: rgba);
}
