import 'dart:io';

import 'context_after_await.dart';

/// `dart run tool/check_context_after_await.dart`: exits 3 listing every
/// place a widget's context may be used once the widget is gone that the
/// `use_build_context_synchronously` lint does not see (a suppressed lint, a
/// deferred callback with no mounted check, GlobalKeys a provider shares
/// across routes), 1 when nothing was read. The rules are in
/// context_after_await.dart.
void main() {
  final reach = scanContextAfterAwait(Directory.current.path);
  if (reach.scanned == 0) {
    stderr.writeln('no Dart sources under lib: run from mobile/flutter');
    exit(1);
  }
  stdout.writeln(
    'scanned ${reach.scanned} files: ${reach.findings.length} contexts that '
    'may be used after the widget is gone',
  );
  for (final finding in reach.findings) {
    stdout.writeln('  $finding');
  }
  if (reach.findings.isNotEmpty) exit(3);
}
