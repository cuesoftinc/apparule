import 'dart:io';

import 'sample_reach.dart';

/// `dart run tool/store/check_sample_reach.dart`: exits 3 listing every place
/// a prod build shows sample data or answers from a fake while the API is
/// set, 1 when nothing was read. The rules are in sample_reach.dart.
void main() {
  final reach = scanSampleReach(Directory.current.path);
  if (reach.scanned == 0) {
    stderr.writeln('no Dart sources under lib/src: run from mobile/flutter');
    exit(1);
  }
  stdout.writeln(
    'scanned ${reach.scanned} files: ${reach.findings.length} prod paths to '
    'sample data',
  );
  for (final finding in reach.findings) {
    stdout.writeln('  $finding');
  }
  if (reach.findings.isNotEmpty) exit(3);
}
