import 'dart:io';

/// What a scan of `lib/src` found: the files read and each prod path to
/// sample data, sorted.
typedef SampleReach = ({int scanned, List<String> findings});

final RegExp _sampleImport = RegExp(
  r"^import 'package:apparule/src/core/sample/([a-z_]+)\.dart';",
  multiLine: true,
);
final RegExp _fallbackCall = RegExp(r'=>\s*_fallback\.([a-zA-Z]+)\(');
final RegExp _sampleFactory = RegExp(r'\b([A-Z]\w*)\.(sample\w*)\(');
final RegExp _fakeDefault = RegExp(r'\(ref\)\s*=>\s*(\w+Fake)\(');
final RegExp _providerName = RegExp(r'\b(\w+Provider)\s*=');
final RegExp _seedPath = RegExp(
  r"(startsWith\(\s*)?'(/(?:demo|social)/[^']*)'",
);
final RegExp _localId = RegExp(r"\bid:\s*'([a-z]+)-\$");
final RegExp _codeDefault = RegExp(
  r"(?:\?\?\s*|@Default\(\s*|(?:[cC]urrency|[cC]ountry)\s*=\s*|\bcountry:\s*)'([A-Z]{2,3})'",
);
final RegExp _countryList = RegExp(r"\(\s*'[A-Z]{2}',\s*'[A-Z][a-z]");

/// Optimistic rows the server's answer replaces.
const Set<String> _optimisticIds = <String>{'optimistic', 'pending'};

/// Scans the Dart sources under [root]/lib/src.
///
/// A prod path to sample data is any of: a file outside the fakes importing
/// `core/sample/`, a call to a `.sample()` factory, an API repository keeping
/// a fake `_fallback`, a provider whose default is a fake nothing overrides,
/// a dev seed path (`/demo/`, `/social/`), a row the screen keeps without
/// the server (a client id that is not `optimistic-` or `pending-`), and a
/// hard-coded currency or country default or country list.
SampleReach scanSampleReach(String root) {
  final findings = <String>{};
  var scanned = 0;
  final src = Directory('$root/lib/src');
  if (!src.existsSync()) return (scanned: 0, findings: <String>[]);
  final di = File('$root/lib/src/app/di.dart');
  final overrides = di.existsSync() ? di.readAsStringSync() : '';
  for (final entity in src.listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final path = entity.path.substring(root.length + 1);
    if (path.endsWith('.g.dart') || path.endsWith('.freezed.dart')) continue;
    scanned++;
    final dev =
        path.endsWith('_fake.dart') ||
        path.endsWith('_states.dart') ||
        path == 'lib/src/app/di.dart' ||
        path.startsWith('lib/src/core/sample/');
    if (dev) continue;
    final source = entity.readAsStringSync();
    for (final match in _sampleImport.allMatches(source)) {
      findings.add('$path imports core/sample/${match.group(1)}.dart');
    }
    for (final match in _sampleFactory.allMatches(source)) {
      final before = source.substring(0, match.start);
      if (before.endsWith('factory ')) continue;
      findings.add('$path calls ${match.group(1)}.${match.group(2)}()');
    }
    if (path.endsWith('_api.dart')) {
      for (final match in _fallbackCall.allMatches(source)) {
        findings.add('$path answers ${match.group(1)}() from its fake');
      }
    }
    for (final match in _fakeDefault.allMatches(source)) {
      final names = _providerName
          .allMatches(source.substring(0, match.start))
          .toList();
      final name = names.isEmpty ? null : names.last.group(1);
      if (name != null && overrides.contains('$name.overrideWith(')) continue;
      findings.add(
        '$path defaults ${name ?? 'a provider'} to ${match.group(1)}',
      );
    }
    for (final match in _seedPath.allMatches(source)) {
      if (match.group(1) != null) continue;
      findings.add('$path points at dev seed path ${match.group(2)}');
    }
    if (path.contains('/presentation/')) {
      for (final match in _localId.allMatches(source)) {
        if (_optimisticIds.contains(match.group(1))) continue;
        findings.add(
          '$path keeps local-only rows (${match.group(1)}-) the server '
          'never stores',
        );
      }
    }
    for (final match in _codeDefault.allMatches(source)) {
      findings.add('$path hard-codes ${match.group(1)} as a default');
    }
    if (_countryList.hasMatch(source)) {
      findings.add('$path hard-codes a country list');
    }
  }
  return (scanned: scanned, findings: findings.toList()..sort());
}
