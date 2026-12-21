import 'dart:convert';
import 'dart:io';

import 'test_assertions.dart';

/// `dart run tool/check_test_assertions.dart` (from mobile/flutter): a test
/// must check something our code decides. Fails a presence-only or
/// mock-call-only test that scripts/test-assertions-baseline.json does not
/// list with a reason, and a baseline entry for a test that is gone or no
/// longer has that shape. `--list` prints every such test as TSV and ignores
/// the baseline. Exits 3 on a finding, 1 when it could not read.
const _baseline = '../../scripts/test-assertions-baseline.json';
const _prefix = 'mobile/flutter/';
const _presenceOnly = 'only asserts that a widget is on screen';
const _mockOnly = 'only verifies that a mock was called';

void main(List<String> args) {
  final root = Directory.current.path;
  if (!Directory('$root/test').existsSync()) {
    stderr.writeln('no tests under test: run from mobile/flutter');
    exit(1);
  }
  final found = scanTestAssertions(root, prefix: _prefix);
  if (args.contains('--list')) {
    stdout.writeln('file\tline\ttest\tpattern');
    for (final t in found) {
      stdout.writeln('${t.file}\t${t.line}\t${t.title}\t${t.pattern}');
    }
    return;
  }

  final file = File('$root/$_baseline');
  final entries = <(String, String)>{};
  if (file.existsSync()) {
    final Object? decoded;
    try {
      decoded = jsonDecode(file.readAsStringSync());
    } on FormatException catch (e) {
      stderr.writeln('$_baseline is not valid JSON: ${e.message}');
      exit(1);
    }
    if (decoded is! List) {
      stderr.writeln('$_baseline must be an array of { file, test, reason }');
      exit(1);
    }
    for (final entry in decoded) {
      final map = entry is Map<String, dynamic> ? entry : null;
      final path = map?['file'];
      final test = map?['test'];
      final reason = map?['reason'];
      if (path is! String ||
          test is! String ||
          reason is! String ||
          path.trim().isEmpty ||
          test.trim().isEmpty ||
          reason.trim().isEmpty) {
        stderr.writeln(
          '$_baseline needs a file, a test and a reason in every '
          'entry',
        );
        exit(1);
      }
      if (path.startsWith(_prefix)) entries.add((path, test));
    }
  }

  final listed = {for (final t in found) (t.file, t.title)};
  final problems = <String>[
    for (final t in found)
      if (!entries.contains((t.file, t.title)))
        _problem(t.file, t.line, t.title, t.pattern == 'P'),
  ];
  final stale = <String>[
    for (final e in entries)
      if (!listed.contains(e)) _staleEntry(e.$1, e.$2),
  ];
  if (problems.isNotEmpty) {
    stderr.writeln(
      '${problems.length} test(s) check nothing our code decides:\n\n'
      '${problems.join('\n')}\n\n'
      'Assert behaviour our code decides (a gate, a computed value, a request '
      'built from inputs, an error branch the widget owns). If the test truly '
      'guards something nothing else catches, add it to '
      'scripts/test-assertions-baseline.json with a reason a reviewer can '
      'judge.',
    );
  }
  if (stale.isNotEmpty) {
    stderr.writeln(
      '${stale.length} stale baseline entries:\n\n'
      '${stale.join('\n')}',
    );
  }
  if (problems.isNotEmpty || stale.isNotEmpty) exit(3);
  stdout.writeln(
    'check_test_assertions: ${found.length} presence-only or mock-call-only '
    'test(s), all in scripts/test-assertions-baseline.json.',
  );
}

String _problem(String file, int line, String title, bool presence) =>
    '$file:$line  $title\n    ${presence ? _presenceOnly : _mockOnly}';

String _staleEntry(String file, String title) =>
    '$file  $title\n    $_baseline lists a test that no longer exists or is '
    'no longer presence-only or mock-call-only: remove the entry';
