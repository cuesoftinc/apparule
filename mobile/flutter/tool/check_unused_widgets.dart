import 'dart:io';

import 'unused_widgets.dart';

/// `dart run tool/check_unused_widgets.dart`: exits 3 listing every public
/// widget under lib/src/features/**/presentation that nothing else in lib
/// names (built, but never on screen), every allowlist entry that is no
/// longer needed and every entry with no reason; 1 when nothing was read.
/// Justified exceptions go in tool/unused_widgets_allowlist.txt, one class
/// name per line followed by `# reason`.
void main() {
  final root = Directory.current.path;
  final allowFile = File('$root/tool/unused_widgets_allowlist.txt');
  final scan = scanUnusedWidgets(root, allowlist: readAllowlist(allowFile));
  if (scan.scanned == 0) {
    stderr.writeln(
      'no presentation widgets under lib: run from mobile/flutter',
    );
    exit(1);
  }
  final bare = allowlistEntriesWithoutReason(allowFile);
  stdout.writeln(
    'scanned ${scan.scanned} widgets: ${scan.unused.length} that nothing '
    'else in lib uses, ${scan.staleAllowlist.length} stale allowlist entries',
  );
  for (final widget in scan.unused) {
    stdout.writeln('  unused: $widget');
  }
  for (final name in scan.staleAllowlist) {
    stdout.writeln('  allowlisted but used or gone, drop it: $name');
  }
  for (final line in bare) {
    stdout.writeln('  allowlisted with no reason: $line');
  }
  if (scan.unused.isNotEmpty ||
      scan.staleAllowlist.isNotEmpty ||
      bare.isNotEmpty) {
    stdout.writeln(
      'Connect the widget where a customer reaches it, delete it, or list it '
      'in tool/unused_widgets_allowlist.txt with the reason.',
    );
    exit(3);
  }
}
