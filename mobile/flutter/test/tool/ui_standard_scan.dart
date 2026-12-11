import 'dart:io';

/// Source scan behind the app UI standard: one rule per finding code.
/// Run `dart test/tool/ui_standard_scan.dart` from mobile/flutter for the
/// full list; `ui_standard_test.dart` fails the build on any finding that is
/// not on a named allowlist.
class Finding {
  const Finding(this.rule, this.file, this.line, this.detail);
  final String rule;
  final String file;
  final int line;
  final String detail;

  @override
  String toString() => '$rule  $file:$line  $detail';
}

const spaceScale = <double>[2, 4, 6, 8, 10, 12, 14, 16, 20, 24, 28, 32, 40];
const radiusScale = <double>[4, 8, 12, 16, 20, 24, 40, 100];

/// Files that implement the standard parts; the raw-control rules do not
/// apply inside them.
bool isStandardPart(String file) => file.startsWith('core/ui/');

Map<String, String> loadSources([String root = 'lib/src']) {
  final out = <String, String>{};
  for (final f in Directory(root).listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart')) continue;
    if (f.path.endsWith('.g.dart') || f.path.endsWith('.freezed.dart')) {
      continue;
    }
    out[f.path.substring(root.length + 1)] = f.readAsStringSync();
  }
  return out;
}

/// Blanks `//` comments and string bodies, keeping offsets and newlines.
String stripNoise(String s) {
  final b = StringBuffer();
  var i = 0;
  while (i < s.length) {
    final c = s[i];
    if (c == '/' && i + 1 < s.length && s[i + 1] == '/') {
      while (i < s.length && s[i] != '\n') {
        b.write(' ');
        i++;
      }
    } else if (c == "'" || c == '"') {
      final q = c;
      final triple = s.startsWith(q * 3, i);
      b.write(q);
      i += triple ? 3 : 1;
      while (i < s.length) {
        if (s[i] == r'\') {
          b.write('  ');
          i += 2;
          continue;
        }
        if (triple ? s.startsWith(q * 3, i) : s[i] == q) break;
        b.write(s[i] == '\n' ? '\n' : ' ');
        i++;
      }
      b.write(triple ? q * 3 : q);
      i += triple ? 3 : 1;
    } else {
      b.write(c);
      i++;
    }
  }
  return b.toString();
}

int lineOf(String s, int offset) =>
    '\n'.allMatches(s.substring(0, offset)).length + 1;

int _matchClose(String s, int open) {
  const pairs = {'(': ')', '[': ']', '{': '}'};
  final stack = <String>[];
  for (var i = open; i < s.length; i++) {
    final c = s[i];
    if (pairs.containsKey(c)) {
      stack.add(pairs[c]!);
    } else if (c == ')' || c == ']' || c == '}') {
      if (stack.isEmpty || stack.removeLast() != c) return -1;
      if (stack.isEmpty) return i;
    }
  }
  return -1;
}

/// Offset of the unmatched opener enclosing [at], or -1.
int _enclosing(String s, int at, String open) {
  const close = {')': '(', ']': '[', '}': '{'};
  final stack = <String>[];
  for (var i = at - 1; i >= 0; i--) {
    final c = s[i];
    if (close.containsKey(c)) {
      stack.add(close[c]!);
    } else if (c == '(' || c == '[' || c == '{') {
      if (stack.isNotEmpty && stack.last == c) {
        stack.removeLast();
      } else if (stack.isEmpty) {
        if (c == open) return i;
      }
    }
  }
  return -1;
}

class ButtonCall {
  ButtonCall(this.offset, this.kind, this.size, this.args);
  final int offset;
  final String kind;
  final String size;
  final String args;
  bool get filled =>
      kind == 'primary' ||
      kind == 'destructive' ||
      kind == 'tonal' ||
      kind == 'gradientPrimary';
}

final _buttonRe = RegExp(r'(?<![A-Za-z_.])Button\(');

List<Finding> scanButtons(String file, String raw) {
  final s = stripNoise(raw);
  final groups = <Object, List<ButtonCall>>{};
  for (final m in _buttonRe.allMatches(s)) {
    final open = m.end - 1;
    final close = _matchClose(s, open);
    if (close < 0) continue;
    final args = s.substring(open, close);
    final kinds = RegExp(r'ButtonKind\.(\w+)').allMatches(args).toList();
    // A kind chosen by an expression is not one fixed rung: never counted.
    final kind = kinds.length > 1
        ? 'dynamic'
        : RegExp(r'kind:\s*ButtonKind\.(\w+)').firstMatch(args)?.group(1) ??
              'primary';
    final size =
        RegExp(r'size:\s*ButtonSize\.(\w+)').firstMatch(args)?.group(1) ?? 'md';
    final call = ButtonCall(m.start, kind, size, args);
    final near = _enclosing(s, m.start, '(');
    if (near > 0 && RegExp(r'\.add\s*$').hasMatch(s.substring(0, near))) {
      // `children.add(Button(...))` / cascade: group by receiver + method.
      final before = s.substring(0, near);
      final recv =
          RegExp(
            r'(\w+)\s*(?:\.add\(|\n\s*\.\.add\()',
          ).allMatches(before).lastOrNull?.group(1) ??
          '?';
      final method =
          RegExp(
            r'\n  [A-Za-z<][^\n]*\)\s*(async\s*)?\{\n',
          ).allMatches(before).lastOrNull?.start ??
          0;
      groups.putIfAbsent('$recv@$method', () => []).add(call);
      continue;
    }
    final list = _enclosing(s, m.start, '[');
    if (list < 0) continue;
    groups.putIfAbsent(list, () => []).add(call);
  }
  final out = <Finding>[];
  groups.forEach((list, calls) {
    // The widget holding the list: Column(, Row(, Wrap( ...
    final paren = list is int ? _enclosing(s, list, '(') : -1;
    var parent = list is int ? '' : 'Column';
    if (paren > 0) {
      parent =
          RegExp(r'(\w+)\s*$').firstMatch(s.substring(0, paren))?.group(1) ??
          '';
    }
    final line = lineOf(s, calls.first.offset);
    final filled = calls.where((c) => c.filled).length;
    if (calls.length > 1 && filled > 1 && !_exclusive(s, list, calls)) {
      out.add(
        Finding(
          'B1-many-filled',
          file,
          line,
          '$filled filled buttons in one group '
              '(${calls.map((c) => c.kind).join(', ')})',
        ),
      );
    }
    final vertical =
        parent == 'Column' || parent == 'ListView' || parent == 'youActions';
    if (vertical && calls.length >= 3 && !_exclusive(s, list, calls)) {
      out.add(
        Finding(
          'B2-stacked-3',
          file,
          line,
          '${calls.length} buttons stacked in a $parent',
        ),
      );
    }
    final secondaries = calls
        .where((c) => !c.filled && c.kind != 'dynamic')
        .length;
    if (vertical && secondaries >= 2 && !_exclusive(s, list, calls)) {
      out.add(
        Finding(
          'B3-stacked-secondaries',
          file,
          line,
          '$secondaries secondary buttons stacked, belong side by side',
        ),
      );
    }
    if (calls.length > 1 &&
        calls.map((c) => c.size).toSet().length > 1 &&
        !_exclusive(s, list, calls)) {
      out.add(
        Finding(
          'B4-mixed-size',
          file,
          line,
          'sizes ${calls.map((c) => c.size).join('/')} in one group',
        ),
      );
    }
    for (final c in calls) {
      if (c.kind == 'tonal' &&
          calls.length > 1 &&
          calls.any((o) => o.kind == 'primary')) {
        out.add(
          Finding(
            'B5-secondary-not-outline',
            file,
            lineOf(s, c.offset),
            'tonal secondary beside a primary',
          ),
        );
      }
    }
  });
  return out;
}

/// Buttons chosen by a ternary or `if` branch are alternatives, never
/// shown together: treat a list whose calls are split by `?`, `:` or `if`.
bool _exclusive(String s, Object list, List<ButtonCall> calls) {
  for (var i = 0; i < calls.length - 1; i++) {
    final between = s.substring(calls[i].offset, calls[i + 1].offset);
    if (RegExp(r'\belse\b|\bcase\b').hasMatch(between)) return true;
    // Text, rows or lists between two buttons: they are not one stack.
    final gap = between.replaceAll(RegExp(r'Button\([^;]*?\n\s*\)'), '');
    if (RegExp(
      r'\bText\(|\bRow\(|\bAppFlatRow\(|\bFor\b|\bfor \(',
    ).hasMatch(gap)) {
      return true;
    }
    final lead = s.substring(0, calls[i + 1].offset).trimRight();
    if (lead.endsWith(':') || lead.endsWith('?')) return true;
  }
  return false;
}

/// A button forced taller than the one standard height.
List<Finding> scanOversized(String file, String raw) {
  if (isStandardPart(file)) return const [];
  final s = stripNoise(raw);
  final out = <Finding>[];
  for (final m in RegExp(
    r'(SizedBox|ConstrainedBox|Container)\([^;]*?\b(?:height|minHeight): '
    r'(\d+(?:\.\d+)?)[^;]*?child: Button\(',
  ).allMatches(s)) {
    final h = double.parse(m.group(2)!);
    if (h > 44 && !m.group(0)!.contains('child: Button(\n')) {
      out.add(
        Finding(
          'B7-oversized-button',
          file,
          lineOf(s, m.start),
          'Button forced to $h, the standard is 44',
        ),
      );
    }
  }
  for (final m in RegExp('minimumSize:|fixedSize:').allMatches(s)) {
    out.add(
      Finding(
        'B7-oversized-button',
        file,
        lineOf(s, m.start),
        'button size forced outside the Button part',
      ),
    );
  }
  return out;
}

List<Finding> scanFields(String file, String raw) {
  final s = stripNoise(raw);
  final out = <Finding>[];
  void add(String rule, RegExp re, String detail) {
    for (final m in re.allMatches(s)) {
      out.add(Finding(rule, file, lineOf(s, m.start), detail));
    }
  }

  if (!isStandardPart(file)) {
    add(
      'F1-raw-field',
      RegExp(
        '(?<![A-Za-z_.])(TextField|TextFormField|CupertinoTextField|'
        r'DropdownButton|DropdownButtonFormField|DropdownMenu)(<[\w?]+>)?\(',
      ),
      'raw text field or dropdown, use AppTextField / AppSelectField',
    );
  }
  add(
    'F2-underline-field',
    RegExp('UnderlineSelect|UnderlineInputBorder'),
    'underline field, use the boxed AppSelectField / AppTextField',
  );
  return out;
}

List<Finding> scanRawControls(String file, String raw) {
  if (isStandardPart(file)) return const [];
  final s = stripNoise(raw);
  final out = <Finding>[];
  final re = RegExp(
    '(?<![A-Za-z_.])(ElevatedButton|TextButton|OutlinedButton|FilledButton|'
    'IconButton|Switch|SwitchListTile|Checkbox|Radio|Slider|AlertDialog|'
    'SnackBar|Card|ListTile|Chip|ChoiceChip|FilterChip|ActionChip|'
    'CircleAvatar|BottomNavigationBar|NavigationBar|TabBar|AppBar|'
    'CupertinoButton|CupertinoSwitch|CupertinoAlertDialog|'
    'CupertinoActionSheet|CupertinoNavigationBar|CupertinoTabBar|'
    'CircularProgressIndicator|LinearProgressIndicator|'
    'CupertinoActivityIndicator|Divider|PopupMenuButton|'
    'showDialog|showModalBottomSheet|showCupertinoDialog|'
    r'showCupertinoModalPopup)(<[\w?]+>)?\(',
  );
  for (final m in re.allMatches(s)) {
    out.add(
      Finding(
        'C1-raw-control',
        file,
        lineOf(s, m.start),
        '${m.group(1)} where a standard part exists',
      ),
    );
  }
  return out;
}

double? _num(String t) => double.tryParse(t);

class Edit {
  Edit(this.start, this.end, this.text);
  final int start;
  final int end;
  final String text;
}

String _spaceName(double v) => 'AppSpaceTokens.s${v.toInt()}';
final _radiusNames = <double, String>{
  4: 'xs',
  8: 'sm',
  12: 'md',
  16: 'lg',
  20: 'xl',
  24: 'r2xl',
  40: 'r3xl',
  100: 'full',
};

List<Finding> scanTokens(String file, String raw, [List<Edit>? edits]) {
  if (file.startsWith('core/theme/')) return const [];
  final s = stripNoise(raw);
  final out = <Finding>[];
  for (final m in RegExp(r'Color\(0x[0-9A-Fa-f]+\)').allMatches(s)) {
    out.add(Finding('T1-color-literal', file, lineOf(s, m.start), m.group(0)!));
  }
  for (final m in RegExp(
    r'(?<![A-Za-z_.])Colors\.(?!transparent)(\w+)',
  ).allMatches(s)) {
    out.add(Finding('T1-color-literal', file, lineOf(s, m.start), m.group(0)!));
  }
  // Spacing: numeric literals in EdgeInsets / SizedBox / gap / spacing.
  final spaceRe = RegExp(
    r'(EdgeInsets(?:Directional)?\.(?:all|symmetric|only|fromLTRB|directional)'
    '|SizedBox|spacing:|runSpacing:)',
  );
  for (final m in spaceRe.allMatches(s)) {
    final start = m.end;
    var end = start;
    if (m.group(0)!.endsWith(':')) {
      end = s.indexOf(RegExp(r'[,\n)]'), start);
    } else {
      final open = s.indexOf('(', start - 1);
      if (open != start) continue;
      end = _matchClose(s, open);
    }
    if (end < 0) continue;
    final body = s.substring(start, end);
    if (m.group(0) == 'SizedBox' &&
        !RegExp(r'^\(\s*(width|height)\s*:').hasMatch(body)) {
      continue;
    }
    // A sized box that wraps a child is a fixed part box, not a spacer.
    if (m.group(0) == 'SizedBox' && body.contains('child:')) continue;
    for (final n in RegExp(
      r'(?<![\w.])(\d+(?:\.\d+)?)(?![\w.])',
    ).allMatches(body)) {
      final v = _num(n.group(1)!);
      if (v == null || v == 0) continue;
      if (edits != null && spaceScale.contains(v)) {
        edits.add(
          Edit(start + n.start, start + n.end, _spaceName(v)),
        );
      }
      final scaleNote = spaceScale.contains(v)
          ? ' (on scale, use AppSpaceTokens)'
          : ' (off scale)';
      out.add(
        Finding(
          'T2-spacing-literal',
          file,
          lineOf(s, m.start),
          '${m.group(0)} ${v.toStringAsFixed(v % 1 == 0 ? 0 : 1)}$scaleNote',
        ),
      );
    }
  }
  for (final m in RegExp(
    r'BorderRadius\.(circular|all)\((Radius\.circular\()?(\d+(?:\.\d+)?)',
  ).allMatches(s)) {
    final v = _num(m.group(3)!)!;
    if (edits != null && _radiusNames.containsKey(v)) {
      edits.add(
        Edit(
          m.start + m.group(0)!.length - m.group(3)!.length,
          m.start + m.group(0)!.length,
          'AppRadiusTokens.${_radiusNames[v]}',
        ),
      );
    }
    out.add(
      Finding(
        'T3-radius-literal',
        file,
        lineOf(s, m.start),
        '$v${radiusScale.contains(v) ? ' (on scale)' : ' (off scale)'}',
      ),
    );
  }
  return out;
}

/// A field or select inside the same row as a Button: their radii differ on
/// Android (pill button, boxed field).
List<Finding> scanPairedRadius(String file, String raw) {
  final s = stripNoise(raw);
  final out = <Finding>[];
  for (final m in RegExp(r'(?<![A-Za-z_.])Row\(').allMatches(s)) {
    final close = _matchClose(s, m.end - 1);
    if (close < 0) continue;
    final body = s.substring(m.start, close);
    final matched = RegExp(
      r'(?<![A-Za-z_.])Button\([^;]*?matchField: true',
    ).hasMatch(body);
    if (RegExp(r'(?<![A-Za-z_.])Button\(').hasMatch(body) &&
        RegExp(
          r'AppTextField\(|AppSelectField\(|SearchField\(',
        ).hasMatch(body) &&
        !matched) {
      out.add(
        Finding(
          'B6-field-beside-button',
          file,
          lineOf(s, m.start),
          'field and Button in one Row, radii must match',
        ),
      );
    }
  }
  return out;
}

/// The one file that may import an icon package.
const iconVocabularyFile = 'core/ui/app_icons.dart';

final _iconImportRe = RegExp(
  r'''^\s*(?:import|export)\s+['"]package:(?:phosphor_flutter|'''
  r'lucide_icons_flutter|lucide_icons|font_awesome_flutter|iconsax\w*|'
  r'heroicons|material_symbols_icons|flutter_lucide)/',
  multiLine: true,
);

List<Finding> scanIconImports(String file, String raw) {
  if (file == iconVocabularyFile) return const [];
  return <Finding>[
    for (final m in _iconImportRe.allMatches(raw))
      Finding(
        'I1-icon-package',
        file,
        lineOf(raw, m.start),
        'icon package imported outside $iconVocabularyFile, use AppIcons',
      ),
  ];
}

List<Finding> scanAll(Map<String, String> sources) {
  final out = <Finding>[];
  sources.forEach((file, raw) {
    out
      ..addAll(scanButtons(file, raw))
      ..addAll(scanOversized(file, raw))
      ..addAll(scanFields(file, raw))
      ..addAll(scanRawControls(file, raw))
      ..addAll(scanTokens(file, raw))
      ..addAll(scanPairedRadius(file, raw))
      ..addAll(scanIconImports(file, raw));
  });
  return out;
}

void main(List<String> args) {
  final sources = loadSources();
  if (args.contains('--baseline')) {
    final counts = <String, int>{};
    for (final f in scanAll(sources)) {
      if (!f.rule.startsWith('T') && !f.rule.startsWith('F1')) continue;
      counts['${f.file}|${f.rule}'] = (counts['${f.file}|${f.rule}'] ?? 0) + 1;
    }
    final keys = counts.keys.toList()..sort();
    final b = StringBuffer(
      '// Generated by `dart test/tool/ui_standard_scan.dart --baseline`.\n'
      '// Frozen counts of the literals that are truly bespoke, per file and rule.\n'
      '// A count may fall, never rise. Why they stay:\n'
      '//   T2 1 and 1.3: hairline rules and divider thickness.\n'
      '//   T2 36, 44, 48, 56, 64, 72: control, touch-target and header-slot sizes.\n'
      '//   T2 34: the iOS home-indicator inset.\n'
      '//   T2 60 to 287: clearances over bars, rails and the camera shutter, and\n'
      "//     fixed art boxes, each tied to a neighbouring part's height.\n"
      '//   T2 15, 18, 19, 22, 35, 47, 58, 62: camera and side-rail glyph boxes.\n'
      '//   T3 6 to 32 left: the reel comments panel card (32) and the campaign\n'
      '//     skeleton block (8 after mapping).\n'
      '//   F1: raw fields that are not boxed fields (a pill composer over media,\n'
      '//     text drawn on the story canvas, the expanding caption box).\n'
      '//   T1 has no entries: colours come from AppColors or AppFixedColors.\n'
      'const Map<String, int> uiStandardBaseline = <String, int>{\n',
    );
    for (final k in keys) {
      b.writeln("  '$k': ${counts[k]},");
    }
    b.writeln('};');
    File('test/tool/ui_standard_baseline.dart').writeAsStringSync(b.toString());
    return;
  }
  if (args.contains('--fix')) {
    sources.forEach((file, raw) {
      final edits = <Edit>[];
      scanTokens(file, raw, edits);
      if (edits.isEmpty) return;
      edits.sort((a, b) => b.start.compareTo(a.start));
      var text = raw;
      var last = text.length + 1;
      for (final e in edits) {
        if (e.end > last) continue;
        text = text.replaceRange(e.start, e.end, e.text);
        last = e.start;
      }
      void imp(String name, String path) {
        final line = "import 'package:apparule/src/core/theme/tokens/$path';";
        if (text.contains(name) && !text.contains(line)) {
          text = text.replaceFirst(
            RegExp('^import ', multiLine: true),
            '$line\nimport ',
          );
        }
      }

      imp('AppSpaceTokens', 'spacing_tokens.dart');
      imp('AppRadiusTokens', 'radius_tokens.dart');
      File('lib/src/$file').writeAsStringSync(text);
    });
    return;
  }
  final findings = scanAll(sources);
  final counts = <String, int>{};
  for (final f in findings) {
    counts[f.rule] = (counts[f.rule] ?? 0) + 1;
  }
  stdout.writeln('files read: ${sources.length}');
  for (final e
      in (counts.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) {
    stdout.writeln('${e.key}: ${e.value}');
  }
  stdout.writeln('---');
  findings.forEach(stdout.writeln);
}
