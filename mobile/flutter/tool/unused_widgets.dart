import 'dart:io';

/// A public widget class under `lib/src/features/**/presentation` that no
/// other Dart file under `lib` names: built, but nothing puts it on screen.
class UnusedWidget {
  const UnusedWidget(this.name, this.path);

  final String name;

  /// The file it is declared in, relative to the package root.
  final String path;

  @override
  String toString() => '$name ($path)';
}

/// What one scan found.
class UnusedWidgetScan {
  const UnusedWidgetScan({
    required this.scanned,
    required this.unused,
    required this.staleAllowlist,
  });

  /// Widget classes looked at.
  final int scanned;

  /// Widgets nothing else in lib names, minus the allowlist.
  final List<UnusedWidget> unused;

  /// Allowlist names that are now used or gone: the list only shrinks.
  final List<String> staleAllowlist;
}

final RegExp _widgetClass = RegExp(
  r'^(?:abstract |base |final |sealed |interface )*class ([A-Z]\w*)'
  r'(?:<[^>{]*>)?\s+extends\s+([\w.]*Widget)\b',
  multiLine: true,
);

/// Drops `//` and `/* */` comments, so a doc mention is not a use. Text
/// inside a string literal is kept as it is: a `//` in a URL starts no
/// comment, and a quote inside a comment starts no string.
String stripComments(String source) {
  final out = StringBuffer();
  final n = source.length;
  var i = 0;
  bool at(String s) => source.startsWith(s, i);
  while (i < n) {
    if (at('//')) {
      while (i < n && source[i] != '\n') {
        i++;
      }
      continue;
    }
    if (at('/*')) {
      // Dart block comments nest.
      var depth = 0;
      while (i < n) {
        if (at('/*')) {
          depth++;
          i += 2;
        } else if (at('*/')) {
          depth--;
          i += 2;
          if (depth == 0) break;
        } else {
          i++;
        }
      }
      continue;
    }
    final c = source[i];
    if (c == "'" || c == '"') {
      final raw = i > 0 && (source[i - 1] == 'r' || source[i - 1] == 'R');
      final quote = source.startsWith(c * 3, i) ? c * 3 : c;
      final start = i;
      i += quote.length;
      while (i < n && !source.startsWith(quote, i)) {
        if (!raw && source[i] == r'\' && i + 1 < n) i++;
        if (quote.length == 1 && source[i] == '\n') break;
        i++;
      }
      i = i < n && source.startsWith(quote, i) ? i + quote.length : i;
      out.write(source.substring(start, i > n ? n : i));
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

bool _generated(String path) =>
    path.endsWith('.g.dart') || path.endsWith('.freezed.dart');

/// Whether [other] is a part file of [declaring] (its own generated code).
bool _ownPart(String declaring, String other) {
  final base = declaring.substring(0, declaring.length - '.dart'.length);
  return other == '$base.g.dart' || other == '$base.freezed.dart';
}

/// Reads the allowlist: one class name per line, `#` starts a comment, and
/// every entry carries its reason after the name.
Set<String> readAllowlist(File file) {
  if (!file.existsSync()) return <String>{};
  return <String>{
    for (final line in file.readAsLinesSync())
      if (line.split('#').first.trim().split(RegExp(r'\s+')).first
          case final name when name.isNotEmpty)
        name,
  };
}

/// Allowlist entries with no `# reason` after the name.
List<String> allowlistEntriesWithoutReason(File file) {
  if (!file.existsSync()) return const <String>[];
  return <String>[
    for (final line in file.readAsLinesSync())
      if (line.trim().isNotEmpty &&
          !line.trimLeft().startsWith('#') &&
          (!line.contains('#') || line.split('#')[1].trim().isEmpty))
        line.trim(),
  ];
}

/// [source] without the class [name] itself: its declaration and body, and
/// the State classes built for it (`extends State<Name>`), so what is left
/// names [name] only where something else uses it.
String withoutOwnDeclaration(String source, String name) {
  var out = source;
  for (final head in <RegExp>[
    RegExp('^[^\\n]*class $name\\b', multiLine: true),
    RegExp('^[^\\n]*class \\w+[^\\n{]*State<$name>', multiLine: true),
  ]) {
    for (;;) {
      final match = head.firstMatch(out);
      if (match == null) break;
      final open = out.indexOf('{', match.start);
      if (open < 0) break;
      var depth = 0;
      var end = open;
      for (; end < out.length; end++) {
        final c = out[end];
        if (c == '{') depth++;
        if (c == '}' && --depth == 0) break;
      }
      out = out.replaceRange(
        match.start,
        end + 1 > out.length ? out.length : end + 1,
        '',
      );
    }
  }
  return out;
}

/// Scans the package at [root] (mobile/flutter).
UnusedWidgetScan scanUnusedWidgets(
  String root, {
  Set<String> allowlist = const <String>{},
}) {
  final lib = Directory('$root/lib');
  if (!lib.existsSync()) {
    return const UnusedWidgetScan(
      scanned: 0,
      unused: <UnusedWidget>[],
      staleAllowlist: <String>[],
    );
  }
  final sources = <String, String>{};
  for (final entity in lib.listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final rel = entity.path.substring(root.length + 1).replaceAll(r'\', '/');
    if (rel.startsWith('lib/l10n/generated/')) continue;
    sources[rel] = stripComments(entity.readAsStringSync());
  }
  final presentation = RegExp('^lib/src/features/[^/]+/presentation/');
  final declared = <UnusedWidget>[];
  for (final MapEntry(key: path, value: source) in sources.entries) {
    if (!presentation.hasMatch(path) || _generated(path)) continue;
    for (final match in _widgetClass.allMatches(source)) {
      declared.add(UnusedWidget(match.group(1)!, path));
    }
  }
  final unused = <UnusedWidget>[];
  final used = <String>{};
  for (final widget in declared) {
    final word = RegExp('\\b${widget.name}\\b');
    final named =
        word.hasMatch(
          withoutOwnDeclaration(sources[widget.path]!, widget.name),
        ) ||
        sources.entries.any(
          (e) =>
              e.key != widget.path &&
              !_ownPart(widget.path, e.key) &&
              word.hasMatch(e.value),
        );
    if (named) {
      used.add(widget.name);
    } else if (!allowlist.contains(widget.name)) {
      unused.add(widget);
    }
  }
  final names = <String>{for (final w in declared) w.name};
  final stale = <String>[
    for (final name in allowlist)
      if (used.contains(name) || !names.contains(name)) name,
  ]..sort();
  unused.sort((a, b) => a.path.compareTo(b.path));
  return UnusedWidgetScan(
    scanned: declared.length,
    unused: unused,
    staleAllowlist: stale,
  );
}
