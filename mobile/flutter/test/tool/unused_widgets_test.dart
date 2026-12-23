import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/unused_widgets.dart';

/// The unused widget check finds a presentation widget that nothing else in
/// lib puts on screen, and leaves used, private and allowlisted ones alone.
void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('unused_widgets'));
  tearDown(() => root.deleteSync(recursive: true));

  void write(String path, String source) => File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(source);

  const screen = 'lib/src/features/a/presentation/a_screen.dart';

  List<String> unused({Set<String> allowlist = const <String>{}}) {
    final scan = scanUnusedWidgets(root.path, allowlist: allowlist);
    expect(scan.scanned, greaterThan(0), reason: 'no widget was read');
    return <String>[for (final w in scan.unused) w.toString()];
  }

  test('reads nothing outside lib', () {
    expect(scanUnusedWidgets(root.path).scanned, 0);
  });

  test('a widget nothing names is unused', () {
    write(screen, '''
class LookRow extends ConsumerWidget {
  const LookRow({super.key});
  Widget build(BuildContext context, WidgetRef ref) => const LookRow();
}
''');
    expect(unused(), <String>['LookRow ($screen)']);
  });

  test('a stateful widget is not used by its own State', () {
    write(screen, '''
class Picker extends ConsumerStatefulWidget {
  const Picker({super.key});
  ConsumerState<Picker> createState() => _PickerState();
}

class _PickerState extends ConsumerState<Picker> {
  Widget build(BuildContext context) => const SizedBox();
}
''');
    expect(unused(), <String>['Picker ($screen)']);
  });

  test('a use in another file or elsewhere in its own file counts', () {
    write(screen, '''
class Row1 extends StatelessWidget {
  Widget build(BuildContext context) => const Row2();
}

class Row2 extends StatelessWidget {
  Widget build(BuildContext context) => const SizedBox();
}
''');
    write('lib/src/routing/routes.dart', 'final a = Row1();');
    expect(unused(), isEmpty);
  });

  test('a mention in a comment or its own generated part is no use', () {
    write(screen, '''
class Sheet1 extends StatelessWidget {
  Widget build(BuildContext context) => const SizedBox();
}
''');
    write(
      'lib/src/features/a/presentation/a_screen.g.dart',
      'final a = Sheet1();',
    );
    write('lib/src/b.dart', '/// Opens [Sheet1].\nvoid b() {}');
    expect(unused(), <String>['Sheet1 ($screen)']);
  });

  test('a // inside a string is no comment, and a use after it counts', () {
    write(screen, '''
class Sheet1 extends StatelessWidget {
  Widget build(BuildContext context) => const SizedBox();
}
''');
    write(
      'lib/src/b.dart',
      "const url = 'https://example.test/a'; final a = Sheet1();\n"
          '/* a "quote // in a comment */ void b() {}',
    );
    expect(unused(), isEmpty);
    expect(
      stripComments("final u = 'https://x.test'; // gone\n"),
      "final u = 'https://x.test'; \n",
    );
    expect(
      stripComments(r'final s = "a \" // b"; // c'),
      r'final s = "a \" // b"; ',
    );
    expect(stripComments('/* a /* b */ c */x'), 'x');
  });

  test('private widgets and widgets outside presentation are not read', () {
    write(screen, '''
class _Bone extends StatelessWidget {
  Widget build(BuildContext context) => const SizedBox();
}
''');
    write('lib/src/core/ui/kit.dart', '''
class Kit extends StatelessWidget {
  Widget build(BuildContext context) => const SizedBox();
}
''');
    expect(scanUnusedWidgets(root.path).scanned, 0);
  });

  test('the allowlist excuses a widget, and a stale entry is reported', () {
    write(screen, '''
class Kept extends StatelessWidget {
  Widget build(BuildContext context) => const SizedBox();
}

class Shown extends StatelessWidget {
  Widget build(BuildContext context) => const SizedBox();
}
''');
    write('lib/src/b.dart', 'final b = Shown();');
    final scan = scanUnusedWidgets(
      root.path,
      allowlist: <String>{'Kept', 'Shown', 'Gone'},
    );
    expect(scan.unused, isEmpty);
    expect(scan.staleAllowlist, <String>['Gone', 'Shown']);
  });

  test('the allowlist file needs a reason on every line', () {
    final file = File('${root.path}/allow.txt')
      ..writeAsStringSync(
        '# header\n'
        'Kept  # opened by a deep link\n'
        '\n'
        'Bare\n',
      );
    expect(readAllowlist(file), <String>{'Kept', 'Bare'});
    expect(allowlistEntriesWithoutReason(file), <String>['Bare']);
  });
}
