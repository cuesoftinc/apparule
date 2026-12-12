import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every text input in `lib/src` carries a placeholder: each construction of
/// the field parts (`AppTextField`, `MoneyInput`) and of the raw
/// `TextField`/`TextFormField` passes a `hintText`. An input that must show
/// none carries `// hint-exempt: <reason>` inside its call.
void main() {
  final fields = RegExp(
    r'(?<![\w.])(AppTextField|MoneyInput|TextField|TextFormField)\(',
  );
  const definitions = <String>{
    'lib/src/core/ui/text_field.dart',
    'lib/src/core/ui/money_input.dart',
  };

  List<String> unhinted(String path, String source) {
    final missing = <String>[];
    for (final m in fields.allMatches(source)) {
      final before = source.substring(0, m.start);
      if (RegExp(r'(class|const)\s+$').hasMatch(before)) continue;
      var depth = 1;
      var i = m.end;
      while (depth > 0 && i < source.length) {
        final c = source[i++];
        if (c == '(') depth++;
        if (c == ')') depth--;
      }
      final call = source.substring(m.start, i);
      if (call.contains('hintText') || call.contains('hint-exempt:')) continue;
      final line = '\n'.allMatches(before).length + 1;
      missing.add('$path:$line ${m.group(1)}');
    }
    return missing;
  }

  test('every text field in lib/src has a placeholder', () {
    final files = Directory('lib/src')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !definitions.contains(f.path))
        .toList();
    expect(files, isNotEmpty);
    var constructions = 0;
    final missing = <String>[];
    for (final file in files) {
      final source = file.readAsStringSync();
      constructions += fields.allMatches(source).length;
      missing.addAll(unhinted(file.path, source));
    }
    expect(constructions, greaterThan(80), reason: 'the scan read no fields');
    expect(missing, isEmpty, reason: 'fields without a hintText');
  });

  test('a field with no hintText is caught', () {
    expect(
      unhinted('x.dart', "AppTextField(label: 'A', controller: c)"),
      hasLength(1),
    );
    expect(
      unhinted(
        'x.dart',
        "TextField(decoration: InputDecoration(hintText: 'a'))",
      ),
      isEmpty,
    );
    expect(
      unhinted('x.dart', 'TextField(\n// hint-exempt: cells\n controller: c)'),
      isEmpty,
    );
  });
}
