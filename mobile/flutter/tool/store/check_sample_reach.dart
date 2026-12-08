import 'dart:io';

/// `dart run tool/store/check_sample_reach.dart`: exits 3 listing every place
/// a prod build shows sample data or answers from a fake while the API is
/// set, 1 when nothing was read.
///
/// Two rules: a screen, shell or route file (`presentation/`, `app/`,
/// `routing/`) never imports `core/sample/`, and an API repository never
/// keeps a fake `_fallback` to answer calls the API has no endpoint for.
void main() {
  final findings = <String>[];
  var scanned = 0;
  final sampleImport = RegExp(
    r"^import 'package:apparule/src/core/sample/([a-z_]+)\.dart';",
    multiLine: true,
  );
  final fallbackCall = RegExp(r'=>\s*_fallback\.([a-zA-Z]+)\(');
  for (final entity in Directory('lib/src').listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final path = entity.path;
    if (path.endsWith('.g.dart') || path.endsWith('.freezed.dart')) continue;
    scanned++;
    final source = entity.readAsStringSync();
    final screen =
        path.contains('/presentation/') ||
        path.startsWith('lib/src/routing/') ||
        (path.startsWith('lib/src/app/') && !path.endsWith('/di.dart'));
    if (screen) {
      for (final match in sampleImport.allMatches(source)) {
        findings.add('$path imports core/sample/${match.group(1)}.dart');
      }
    }
    if (path.endsWith('_api.dart')) {
      for (final match in fallbackCall.allMatches(source)) {
        findings.add('$path answers ${match.group(1)}() from its fake');
      }
    }
  }
  if (scanned == 0) {
    stderr.writeln('no Dart sources under lib/src: run from mobile/flutter');
    exit(1);
  }
  stdout.writeln(
    'scanned $scanned files: ${findings.length} prod paths to sample data',
  );
  for (final finding in findings..sort()) {
    stdout.writeln('  $finding');
  }
  if (findings.isNotEmpty) exit(3);
}
