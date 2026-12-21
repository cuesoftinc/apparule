import 'dart:io';

/// A test that checks nothing our code decides.
///
/// `pattern` is `P` (presence-only) or `M` (mock-call-only); `title` is every
/// enclosing group name and then the test name, joined with ' > '.
typedef WeakTest = ({String file, int line, String title, String pattern});

/// The matchers that only say a widget is on screen or is not.
final RegExp _presence = RegExp(
  '^(findsOneWidget|findsWidgets|findsNothing|findsNWidgets|findsAtLeast'
  r'|findsAtLeastNWidgets)\b',
);

/// What acts on the screen: a tap, typed text, a drag, a key, a gesture, a
/// read or write of a provider, or a rebuild with other state.
final RegExp _interaction = RegExp(
  r'\btester\.(tap|tapAt|enterText|drag|dragFrom|fling|longPress|longPressAt'
  '|startGesture|sendKeyEvent|sendKeyDownEvent|sendKeyUpEvent'
  '|scrollUntilVisible|press|pressAndHold|timedDrag|timedFling'
  r'|dragUntilVisible|testTextInput|showKeyboard|pageBack|ensureVisible)\b'
  r'|\.tap\(\)|\bgesture\.|\bTestGesture\b|\.notifier\b|\.read\('
  r'|container\.(read|listen)\b|\bsetState\b',
);

/// A second pump of a widget tree is a rebuild with new input.
final RegExp _pump = RegExp(
  r'\btester\.(pumpWidget|pumpApp|pumpComponent)\s*\('
  r'|(?<![\w.])(pumpApp|pumpComponent)\s*\(',
);

/// A local helper that asserts for the test: an assertion we cannot read.
final RegExp _helperAssertion = RegExp(
  r'(?<![\w.])_?(expect|assert|verify|check)[A-Z]\w*\s*\(',
);

final RegExp _assertionCall = RegExp(
  r'(?<![\w.])(expect|expectLater|verify|verifyNever|verifyInOrder'
  r'|verifyNoMoreInteractions|verifyZeroInteractions)\s*\(',
);

final RegExp _testCall = RegExp(
  r'(?<![\w.])(testWidgets|testGoldens|testGolden|test|group)\s*\(',
);

final RegExp _topLevelFunction = RegExp(
  r'^(?:Future<[^>]*>|Future|void|Widget|Finder|\w+(?:<[^>]*>)?)'
  r'\s+(_?\w+)\s*\(',
  multiLine: true,
);

final RegExp _calledName = RegExp(r'(?<![\w.])(_?\w+)\s*\(');

/// The index just past the string literal that starts at [start].
int _skipString(String s, int start) {
  final quote = s[start];
  final raw = start > 0 && s[start - 1] == 'r';
  if (s.startsWith("'''", start) || s.startsWith('"""', start)) {
    final end = s.substring(start, start + 3);
    var k = start + 3;
    while (k < s.length && !s.startsWith(end, k)) {
      k += (s[k] == r'\' && !raw) ? 2 : 1;
    }
    return k + 3;
  }
  var k = start + 1;
  while (k < s.length && s[k] != quote) {
    if (s[k] == r'\' && !raw) {
      k++;
    } else if (s[k] == r'$' && k + 1 < s.length && s[k + 1] == '{' && !raw) {
      var depth = 0;
      var m = k + 1;
      while (m < s.length) {
        if (s[m] == '{') {
          depth++;
        } else if (s[m] == '}') {
          depth--;
          if (depth == 0) break;
        } else if (s[m] == "'" || s[m] == '"') {
          m = _skipString(s, m) - 1;
        }
        m++;
      }
      k = m;
    }
    k++;
  }
  return k + 1;
}

/// The index of the bracket closing the one at [open], or -1.
int _closing(String s, int open) {
  final opener = s[open];
  final closer = switch (opener) {
    '(' => ')',
    '{' => '}',
    _ => ']',
  };
  var depth = 0;
  var j = open;
  while (j < s.length) {
    final c = s[j];
    if (c == "'" || c == '"') {
      j = _skipString(s, j);
      continue;
    }
    if (s.startsWith('//', j)) {
      final end = s.indexOf('\n', j);
      j = end < 0 ? s.length : end;
      continue;
    }
    if (s.startsWith('/*', j)) {
      final end = s.indexOf('*/', j);
      j = end < 0 ? s.length : end + 2;
      continue;
    }
    if (c == opener) {
      depth++;
    } else if (c == closer) {
      depth--;
      if (depth == 0) return j;
    }
    j++;
  }
  return -1;
}

/// [s] with its line and block comments removed.
String _withoutComments(String s) {
  final out = StringBuffer();
  var j = 0;
  while (j < s.length) {
    final c = s[j];
    if (c == "'" || c == '"') {
      final end = _skipString(s, j).clamp(0, s.length);
      out.write(s.substring(j, end));
      j = end;
    } else if (s.startsWith('//', j)) {
      final end = s.indexOf('\n', j);
      j = end < 0 ? s.length : end;
    } else if (s.startsWith('/*', j)) {
      final end = s.indexOf('*/', j);
      j = end < 0 ? s.length : end + 2;
    } else {
      out.write(c);
      j++;
    }
  }
  return out.toString();
}

/// The arguments of a call, split at the commas that are not nested.
List<String> _arguments(String s) {
  final parts = <String>[];
  var depth = 0;
  var from = 0;
  var j = 0;
  while (j < s.length) {
    final c = s[j];
    if (c == "'" || c == '"') {
      j = _skipString(s, j);
      continue;
    }
    if ('([{'.contains(c)) {
      depth++;
    } else if (')]}'.contains(c)) {
      depth--;
    } else if (c == ',' && depth == 0) {
      parts.add(s.substring(from, j).trim());
      from = j + 1;
    }
    j++;
  }
  final tail = s.substring(from).trim();
  if (tail.isNotEmpty) parts.add(tail);
  return parts;
}

/// A test's name: its string literal(s) joined, or the source text when the
/// name is built from something else.
String _nameOf(String argument) {
  final text = argument.trim();
  final literals = StringBuffer();
  var j = 0;
  while (j < text.length) {
    final c = text[j];
    if (c == 'r' && j + 1 < text.length && "'\"".contains(text[j + 1])) {
      j++;
      continue;
    }
    if (c == "'" || c == '"') {
      final end = _skipString(text, j);
      final triple = text.startsWith("'''", j) || text.startsWith('"""', j);
      final width = triple ? 3 : 1;
      literals.write(text.substring(j + width, end - width));
      j = end;
    } else if (c.trim().isEmpty) {
      j++;
    } else {
      return text.replaceAll(RegExp(r'\s+'), ' ');
    }
  }
  return literals.toString();
}

/// Names of the top-level helpers in [source] that tap, type, drag, read a
/// provider or pump a new tree.
Set<String> _acting(String source) {
  final names = <String>{};
  for (final match in _topLevelFunction.allMatches(source)) {
    final name = match.group(1)!;
    if (name == 'main') continue;
    final open = source.indexOf('(', match.end - 1);
    final close = _closing(source, open);
    if (close < 0) continue;
    var k = close + 1;
    while (k < source.length && ' \n\t'.contains(source[k])) {
      k++;
    }
    if (source.startsWith('async', k)) {
      k += 5;
      while (k < source.length && ' \n\t'.contains(source[k])) {
        k++;
      }
    }
    String body;
    if (k < source.length && source[k] == '{') {
      final end = _closing(source, k);
      body = end < 0 ? '' : source.substring(k, end + 1);
    } else if (source.startsWith('=>', k)) {
      final end = source.indexOf(';', k);
      body = end < 0 ? '' : source.substring(k, end + 1);
    } else {
      continue;
    }
    if (_interaction.hasMatch(body) || _pump.hasMatch(body)) names.add(name);
  }
  return names;
}

/// The pattern of a test body, or null when it checks something.
String? _patternOf(String body, Set<String> acting) {
  final kinds = <String>[];
  final matchers = <String>[];
  for (final match in _assertionCall.allMatches(body)) {
    final open = body.indexOf('(', match.start);
    final close = _closing(body, open);
    if (close < 0) continue;
    final name = match.group(1)!;
    if (name == 'expect' || name == 'expectLater') {
      final args = _arguments(body.substring(open + 1, close));
      kinds.add('expect');
      matchers.add(
        args.length > 1 ? args[1].replaceAll(RegExp(r'\s+'), ' ') : '',
      );
    } else {
      kinds.add('verify');
      matchers.add(name);
    }
  }
  if (kinds.isEmpty || _helperAssertion.hasMatch(body)) return null;
  if (kinds.every((k) => k == 'verify')) return 'M';
  if (matchers.every(_presence.hasMatch)) {
    final called = _calledName.allMatches(body).map((m) => m.group(1)!).toSet();
    if (!_interaction.hasMatch(body) &&
        _pump.allMatches(body).length <= 1 &&
        called.intersection(acting).isEmpty) {
      return 'P';
    }
  }
  return null;
}

/// Every presence-only and mock-call-only test under [root]/test, sorted by
/// file and line. Files are named from the repository root.
///
/// A test is presence-only when every assertion is findsOneWidget,
/// findsWidgets, findsNWidgets or findsNothing and nothing in it, or in the
/// helpers it calls, taps, types, drags, reads a provider or pumps a second
/// tree: it proves a widget is there, which the widget's own source decides.
/// It is mock-call-only when every assertion is a `verify`: it proves a mock
/// was reached, not what our code computed.
List<WeakTest> scanTestAssertions(String root, {String prefix = ''}) {
  final dir = Directory('$root/test');
  if (!dir.existsSync()) return <WeakTest>[];
  final files =
      dir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('_test.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final found = <WeakTest>[];
  for (final file in files) {
    final source = file.readAsStringSync();
    final path = '$prefix${file.path.substring(root.length + 1)}';
    final acting = _acting(source);
    final calls =
        <({String kind, String name, int open, int close, int line})>[];
    for (final match in _testCall.allMatches(source)) {
      final open = source.indexOf('(', match.start);
      final close = _closing(source, open);
      if (close < 0) continue;
      final args = _arguments(source.substring(open + 1, close));
      calls.add((
        kind: match.group(1)!,
        name: args.isEmpty ? '' : _nameOf(args.first),
        open: open,
        close: close,
        line: '\n'.allMatches(source.substring(0, match.start)).length + 1,
      ));
    }
    final groups = calls.where((c) => c.kind == 'group').toList();
    for (final call in calls.where((c) => c.kind != 'group')) {
      final names = [
        for (final g in groups)
          if (g.open < call.open && call.open < g.close) g.name,
      ];
      final body = _withoutComments(
        source.substring(call.open, call.close + 1),
      );
      final pattern = _patternOf(body, acting);
      if (pattern == null) continue;
      found.add((
        file: path,
        line: call.line,
        title: [...names, call.name].join(' > '),
        pattern: pattern,
      ));
    }
  }
  return found;
}
