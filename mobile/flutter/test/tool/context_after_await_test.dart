import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/context_after_await.dart';

/// The context checker finds what `use_build_context_synchronously` does not
/// see, and leaves guarded and live contexts alone (N223).
void main() {
  const deferred =
      'uses a context in a deferred callback with no mounted check';
  const providerKeys =
      'holds GlobalKeys in a provider (one set for every route: scope them to '
      'the route)';
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('context_reach'));
  tearDown(() => root.deleteSync(recursive: true));

  void write(String source) => File('${root.path}/lib/src/a_screen.dart')
    ..createSync(recursive: true)
    ..writeAsStringSync(source);

  List<String> scan() {
    final reach = scanContextAfterAwait(root.path);
    expect(reach.scanned, greaterThan(0), reason: 'no source was read');
    return reach.findings;
  }

  test('reads nothing outside lib', () {
    expect(scanContextAfterAwait(root.path).scanned, 0);
  });

  test('a switched-off lint', () {
    write('''
Future<void> a() async {
  await b();
  // ignore: use_build_context_synchronously
  showAppToast(context, 'done');
}
''');
    expect(scan(), <String>[
      'lib/src/a_screen.dart:3 switches off use_build_context_synchronously',
    ]);
  });

  test('a context in a deferred callback with no mounted check', () {
    write('''
void a() {
  save().then((_) => showAppToast(context, 'saved'));
  Future<void>.delayed(d, () {
    Navigator.of(context).pop();
  });
  WidgetsBinding.instance.addPostFrameCallback((_) {
    showDialog<void>(context: context, builder: (context) => const B());
  });
  Timer(d, () => context.go('/'));
}
''');
    expect(scan(), <String>[
      'lib/src/a_screen.dart:2 $deferred',
      'lib/src/a_screen.dart:3 $deferred',
      'lib/src/a_screen.dart:6 $deferred',
      'lib/src/a_screen.dart:9 $deferred',
    ]);
  });

  test('GlobalKeys a provider shares across routes', () {
    write('''
final Provider<Map<Page, GlobalKey>> pageKeysProvider =
    Provider<Map<Page, GlobalKey>>((ref) => <Page, GlobalKey>{});
''');
    expect(scan(), <String>['lib/src/a_screen.dart:1 $providerKeys']);
  });

  test('guarded, live and unrelated callbacks pass', () {
    write('''
void a() {
  save().then((_) {
    if (!mounted) return;
    showAppToast(context, 'saved');
  });
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (context.mounted) context.go('/');
  });
  ref.listen(provider, (previous, next) => goAfterSave(context, ref));
  save().then((value) => setState(() => saved = value));
  showDialog<void>(context: context, builder: (context) => const B());
  final messenger = ScaffoldMessenger.of(context);
  save().whenComplete(() => messenger.showSnackBar(bar));
}
''');
    expect(scan(), isEmpty);
  });
}
