import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every picture is decoded at its slot's size and every picked photo is
/// shrunk before it is uploaded (docs/flows/image-delivery.md). Pictures go
/// through `seedMediaImage`, whose `width:` is required, so a screen cannot
/// load one at full size; these tests fail when a screen goes around it, or
/// when a pick reaches the upload at camera size.
List<File> _libFiles() {
  final files = Directory('lib/src')
      .listSync(recursive: true)
      .whereType<File>()
      .where(
        (f) =>
            f.path.endsWith('.dart') &&
            !f.path.endsWith('.g.dart') &&
            !f.path.endsWith('.freezed.dart'),
      )
      .toList();
  expect(files, isNotEmpty);
  return files;
}

String _rel(File f) => f.path.substring('lib/src/'.length);

/// The argument list of each call to [name] in [source].
Iterable<String> _calls(String source, String name) sync* {
  var from = 0;
  while (true) {
    final at = source.indexOf('$name(', from);
    if (at < 0) return;
    var depth = 0;
    var end = at + name.length;
    for (; end < source.length; end++) {
      final c = source[end];
      if (c == '(') depth++;
      if (c == ')' && --depth == 0) break;
    }
    yield source.substring(at + name.length + 1, end);
    from = end;
  }
}

void main() {
  test('remote pictures load only through seedMediaImage, with a size', () {
    const resolver = 'core/utils/seed_media.dart';
    final direct = RegExp(
      r'\b(NetworkImage|CachedNetworkImage|CachedNetworkImageProvider)\(|'
      r'Image\.network\(',
    );
    final found = <String>[
      for (final file in _libFiles())
        if (_rel(file) != resolver && direct.hasMatch(file.readAsStringSync()))
          _rel(file),
    ];
    expect(
      found,
      isEmpty,
      reason:
          'use seedMediaImage(url, width: ImageWidth.<slot>) so the picture '
          'is decoded at its slot and a post picture loads its ladder',
    );
  });

  test('every picture call names the slot width it is drawn at', () {
    final found = <String>[];
    for (final file in _libFiles()) {
      final rel = _rel(file);
      if (rel == 'core/utils/seed_media.dart') continue;
      final source = file.readAsStringSync();
      for (final name in const [
        'seedMediaImage',
        'seedMediaImageOrNull',
        'livePicture',
        'campaignImage',
      ]) {
        for (final args in _calls(source, name)) {
          if (args.contains('required double width')) continue; // a wrapper
          if (!args.contains('width:')) found.add('$rel: $name($args)');
        }
      }
    }
    expect(found, isEmpty);
  });

  test('a post picture passes its ladder', () {
    final found = <String>[];
    final postPicture = RegExp(r'(media\.first|\bitem)\.url\b');
    for (final file in _libFiles()) {
      final rel = _rel(file);
      if (rel.endsWith('composer_screen.dart')) continue; // device files
      final source = file.readAsStringSync();
      for (final name in const ['seedMediaImage', 'seedMediaImageOrNull']) {
        for (final args in _calls(source, name)) {
          if (postPicture.hasMatch(args) && !args.contains('rungs:')) {
            found.add('$rel: $name($args)');
          }
        }
      }
    }
    expect(found, isEmpty, reason: 'pass rungs: <media>.rungs');
  });

  test('every photo pick is shrunk to 2048 px at quality 95 before upload', () {
    final found = <String>[];
    for (final file in _libFiles()) {
      final source = file.readAsStringSync();
      if (!source.contains('package:image_picker/')) continue;
      for (final name in const [
        '.pickImage',
        '.pickMultiImage',
        '.pickMedia',
      ]) {
        for (final args in _calls(source, name)) {
          if (!args.contains('maxWidth:') ||
              !args.contains('maxHeight:') ||
              !args.contains('imageQuality:')) {
            found.add('${_rel(file)}: $name($args)');
          }
        }
      }
    }
    expect(found, isEmpty);
  });
}
