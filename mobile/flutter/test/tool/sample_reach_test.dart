import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/store/sample_reach.dart';

/// The store checker finds every way a prod build reaches sample data, and
/// leaves the fakes, the dev seam and real code alone.
void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('sample_reach'));
  tearDown(() => root.deleteSync(recursive: true));

  void write(String path, String source) => File('${root.path}/lib/src/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(source);

  String at(String path, String what) => 'lib/src/$path $what';

  List<String> scan() {
    final reach = scanSampleReach(root.path);
    expect(reach.scanned, greaterThan(0), reason: 'no source was read');
    return reach.findings;
  }

  test('reads nothing outside lib/src', () {
    expect(scanSampleReach(root.path).scanned, 0);
  });

  test('a file outside the fakes importing core/sample', () {
    write(
      'features/a/presentation/a_screen.dart',
      "import 'package:apparule/src/core/sample/sample_media.dart';\n",
    );
    write(
      'features/a/domain/a.dart',
      "import 'package:apparule/src/core/sample/sample_posts.dart';\n",
    );
    write(
      'features/a/data/a_repository_fake.dart',
      "import 'package:apparule/src/core/sample/sample_posts.dart';\n",
    );
    write(
      'app/di.dart',
      "import 'package:apparule/src/core/sample/sample_viewer.dart';\n",
    );
    expect(scan(), <String>[
      at('features/a/domain/a.dart', 'imports core/sample/sample_posts.dart'),
      at(
        'features/a/presentation/a_screen.dart',
        'imports core/sample/sample_media.dart',
      ),
    ]);
  });

  test('a call to a sample factory, not its declaration', () {
    write(
      'features/a/presentation/a_state.dart',
      'class Draft {\n  factory Draft.sample() => Draft();\n  Draft();\n}\n',
    );
    write(
      'features/a/presentation/a_screen.dart',
      'void open() {\n  final d = Draft.sample();\n}\n',
    );
    expect(scan(), <String>[
      at('features/a/presentation/a_screen.dart', 'calls Draft.sample()'),
    ]);
  });

  test('an API repository answering from its fake', () {
    write(
      'features/a/data/a_repository_api.dart',
      'Future<void> post() => _fallback.post();\n',
    );
    expect(scan(), <String>[
      at(
        'features/a/data/a_repository_api.dart',
        'answers post() from its fake',
      ),
    ]);
  });

  test('a fake kept or built outside the fakes, in any form', () {
    write(
      'features/a/data/a_service.dart',
      'class AServiceFake implements AService {\n'
          '  AServiceFake({this.delay});\n'
          '  factory AServiceFake.slow() => AServiceFake(delay: 1);\n'
          '}\n'
          'final aServiceProvider = Provider<AService>((ref) {\n'
          '  final s = 1;\n'
          '  return BServiceFake();\n'
          '});\n',
    );
    write(
      'features/a/data/a_proof.dart',
      'final CameraServiceFake _fake = const CameraServiceFake();\n',
    );
    write('app/di.dart', 'final o = aServiceProvider.overrideWith(f);\n');
    expect(scan(), <String>[
      at('features/a/data/a_proof.dart', 'builds CameraServiceFake'),
      at('features/a/data/a_service.dart', 'builds AServiceFake'),
      at('features/a/data/a_service.dart', 'builds BServiceFake'),
      at(
        'features/a/data/a_service.dart',
        'keeps AServiceFake outside a _fake.dart file',
      ),
    ]);
  });

  test('a provider defaulting to a fake that di.dart does not override', () {
    write(
      'features/a/data/a_repository.dart',
      'final aRepositoryProvider = Provider<A>((ref) => ARepositoryFake());\n'
          'final bRepositoryProvider = Provider<B>((ref) => BRepositoryFake());'
          '\n',
    );
    write('app/di.dart', 'final o = bRepositoryProvider.overrideWith(f);\n');
    expect(scan(), <String>[
      at(
        'features/a/data/a_repository.dart',
        'defaults aRepositoryProvider to ARepositoryFake',
      ),
    ]);
  });

  test('a dev seed or bundle path, outside the one seed resolver', () {
    write(
      'features/a/domain/a.dart',
      "const front = '/demo/front.jpg';\n"
          "bool seeded(String u) => u.startsWith('/social/');\n"
          "const still = 'assets/seed/dev/still.png';\n",
    );
    write(
      'core/utils/seed_media.dart',
      "Image a(String u) => u.startsWith('/social/')\n"
          "    ? AssetImage('assets/seed/dev\$u')\n"
          '    : NetworkImage(u);\n',
    );
    expect(scan(), <String>[
      at(
        'features/a/domain/a.dart',
        'points at dev bundle assets/seed/dev/still.png',
      ),
      at('features/a/domain/a.dart', 'points at dev seed path /demo/front.jpg'),
      at('features/a/domain/a.dart', 'points at dev seed path /social/'),
    ]);
  });

  test('a row the screen keeps without the server', () {
    write(
      'features/a/presentation/a_sheet.dart',
      r"final a = Line(id: 'mine-${n}');"
          '\n'
          r"final b = Line(id: 'optimistic-${n}');"
          '\n'
          r"final c = Line(id: 'pending-${n}');"
          '\n',
    );
    expect(scan(), <String>[
      at(
        'features/a/presentation/a_sheet.dart',
        'keeps local-only rows (mine-) the server never stores',
      ),
    ]);
  });

  test('a hard-coded currency or country default and country list', () {
    write(
      'features/a/domain/a.dart',
      "final c = json['currency'] as String? ?? 'NGN';\n",
    );
    write('features/b/domain/b.dart', "  @Default('USD') String currency,\n");
    write('features/c/domain/c.dart', "  this.country = 'GH',\n");
    write('features/d/presentation/d.dart', "  country: 'KE',\n");
    write(
      'features/e/presentation/e.dart',
      "const all = [('ZA', 'South Africa')];\n",
    );
    write(
      'core/ui/picker.dart',
      "const c = [CurrencyChoice(currency: 'EUR', name: 'Euro')];\n",
    );
    write(
      'core/utils/rates.dart',
      "const r = [(currency: 'GBP', perUnit: 1650), "
          "(currency: 'EUR', perUnit: 1400)];\n",
    );
    write(
      'core/utils/bands.dart',
      "const b = {'GBP': 40000, 'EUR': 100000};\n",
    );
    expect(scan(), <String>[
      at('core/ui/picker.dart', 'offers the fixed currency EUR'),
      at('core/utils/bands.dart', 'hard-codes a per-currency table'),
      at('core/utils/rates.dart', 'hard-codes a per-currency table'),
      at('features/a/domain/a.dart', 'hard-codes NGN as a default'),
      at('features/b/domain/b.dart', 'hard-codes USD as a default'),
      at('features/c/domain/c.dart', 'hard-codes GH as a default'),
      at('features/d/presentation/d.dart', 'hard-codes KE as a default'),
      at('features/e/presentation/e.dart', 'hard-codes a country list'),
    ]);
  });

  test('the fakes, states and sample world are the dev side', () {
    final dev = <String>[
      'features/a/data/a_repository_fake.dart',
      'features/a/data/a_repository_states.dart',
      'core/sample/sample_world.dart',
      'app/prod_overrides.dart',
    ];
    for (final path in dev) {
      write(
        path,
        "import 'package:apparule/src/core/sample/sample_media.dart';\n"
        "const a = '/social/avatars/a.jpg';\n"
        "final c = x ?? 'NGN';\n"
        'final f = CameraServiceFake();\n',
      );
    }
    expect(scan(), isEmpty);
  });

  test('the signed-in account never comes from the sample persona', () {
    final reach = scanSampleReach(Directory.current.path);
    expect(reach.scanned, greaterThan(0), reason: 'run from mobile/flutter');
    const own = <String>[
      'lib/src/routing/routes.dart',
      'lib/src/app/adaptive_host.dart',
      'lib/src/features/profile/presentation/public_profile_screen.dart',
      'lib/src/features/live_events/presentation/live_viewer_screen.dart',
      'lib/src/features/safety/presentation/safety_sheets.dart',
      'lib/src/features/messaging/presentation/message_cards.dart',
      'lib/src/features/stories/presentation/story_creator_screen.dart',
    ];
    expect(
      reach.findings.where((f) => own.any(f.startsWith)),
      isEmpty,
      reason: reach.findings.join('\n'),
    );
  });
}
