import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Fails on a user-visible string literal in `lib/src` that is not in the ARB
/// files: a `Text('...')`, a labelled argument (`title: '...'`, `hint:
/// '...'`, `semanticLabel: '...'` and the like) or a widget parameter
/// default (`this.backLabel = '...'`). A literal that must stay as it is
/// (a language written in itself, a font name) carries `// l10n-ok` on its
/// line or on the line before.
void main() {
  const skippedParts = <String>[
    '/data/',
    '/sample/',
    '/domain/',
    '/tool/',
    '/app/di.dart',
    '/theme/',
    '_fake',
    '_states',
    '.g.dart',
    '.freezed.dart',
  ];
  const labelled =
      'label|title|body|hint|hintText|semanticLabel|tooltip|subtitle|message|'
      'actionLabel|detail|heading|helperText|errorText|confirmLabel|'
      'cancelLabel|backLabel|closeLabel|headline|description|placeholder|'
      'ctaLabel|previousMonthLabel|nextMonthLabel|emptyHint|caption';
  const literal = r"""(?:'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*")""";
  final patterns = <String, RegExp>{
    'Text literal': RegExp(
      '\\b(?:Text|SelectableText)\\(\\s*(?:const\\s+)?($literal)',
    ),
    'labelled literal': RegExp(
      '\\b(?:$labelled)\\s*:\\s*(?:const\\s+)?($literal)',
    ),
    'default literal': RegExp(
      "\\bthis\\.\\w*(?:Label|Title|Hint|Text|Message|Body)\\s*=\\s*($literal)",
    ),
  };
  final words = RegExp('[A-Za-z]{2}');
  // Any other sentence-like literal (a space and a word of three letters)
  // outside logging, errors, patterns and keys.
  final sentence = RegExp(
    r'''(?<![\w$])(?:'((?:[^'\\\n]|\\.)*)'|"((?:[^"\\\n]|\\.)*)")''',
  );
  final notDisplay = RegExp(
    r'(debugPrint|print\(|throw |Exception\(|StateError|ArgumentError|'
    r'assert\(|RegExp\(|Key\(|\bkey:|Uri\.|MethodChannel|\.get\(|'
    r'\.post\(|\.put\(|\.patch\(|\.delete\(|\[\x27|\["|DateFormat|'
    r'log\(|logger|dev\.log|FlutterError|UnsupportedError|UnimplementedError)',
  );
  final identifier = RegExp(r'^[a-z][a-z0-9_.]*$');

  test('no user-visible string literal is hard-coded in lib/src', () {
    final root = Directory('lib/src');
    expect(root.existsSync(), isTrue, reason: 'run from mobile/flutter');
    var scanned = 0;
    final found = <String>[];
    for (final entity in root.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path;
      if (skippedParts.any(path.contains)) continue;
      scanned++;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final trimmed = line.trimLeft();
        if (trimmed.startsWith('//') || line.contains('// l10n-ok')) continue;
        if (i > 0 && lines[i - 1].trim() == '// l10n-ok') continue;
        // A call split over lines: join with the next line for Text( and
        // labelled arguments.
        final joined = i + 1 < lines.length
            ? '$line ${lines[i + 1].trim()}'
            : line;
        if (!notDisplay.hasMatch(line)) {
          for (final m in sentence.allMatches(line)) {
            final inner = _withoutInterpolation(m.group(1) ?? m.group(2) ?? '');
            if (!inner.contains(' ')) continue;
            if (_notDisplay(inner)) continue;
            if (!RegExp('[A-Za-z]{3}').hasMatch(inner)) continue;
            if (RegExp('[<>{};=#%\\\\]').hasMatch(inner)) continue;
            if (!RegExp('^[A-Z]').hasMatch(inner) &&
                !RegExp('\\s[a-z]{3,}').hasMatch(inner)) {
              continue;
            }
            found.add('$path:${i + 1}: sentence literal: $inner');
          }
        }
        for (final entry in patterns.entries) {
          final match = entry.value.firstMatch(joined);
          if (match == null || match.start > line.length) continue;
          final text = match.group(1)!;
          final inner = _withoutInterpolation(
            text.substring(1, text.length - 1),
          );
          if (!words.hasMatch(inner)) continue;
          if (identifier.hasMatch(inner)) continue;
          if (_notDisplay(inner)) continue;
          found.add('$path:${i + 1}: ${entry.key}: $inner');
        }
      }
    }
    expect(scanned, greaterThan(300), reason: 'the guard read too few files');
    expect(
      found,
      isEmpty,
      reason:
          'Move these into lib/l10n/*.arb (en, fr, pt, sw, ar):\n'
          '${found.join('\n')}',
    );
  });
}

/// The literal with `$name` and `${expression}` taken out, so a label that
/// only joins values (`'$title, $price'`) has no words of its own.
String _withoutInterpolation(String value) => value
    .replaceAll(RegExp(r'\$\{[^}]*\}'), '')
    .replaceAll(RegExp(r'\$\w+'), '');

/// A literal that is not words for a person: an address, a camera orbit, or
/// the cut-off start of a literal with a nested expression.
bool _notDisplay(String value) =>
    value.startsWith('http') ||
    RegExp(r'\b(auto|\d*deg)\b').hasMatch(value) ||
    (value.contains(r'${') && !value.contains('}'));
