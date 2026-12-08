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
final RegExp _fakeBuilt = RegExp(r'\b([A-Z]\w*Fake)(?:\.\w+)?\(');
final RegExp _fakeClass = RegExp(r'\bclass\s+([A-Z]\w*Fake)\b');
final RegExp _providerName = RegExp(r'\b(\w+Provider)\s*=');
final RegExp _seedPath = RegExp("'(/(?:demo|social)/[^']*)'");
final RegExp _devBundle = RegExp("'(assets/seed/dev[^']*)'");
final RegExp _rateRow = RegExp(
  r"(?:currency:\s*'[A-Z]{3}',\s*\w+:\s*\d|'[A-Z]{3}'\s*:\s*\d)",
);
final RegExp _localId = RegExp(r"\bid:\s*'([a-z]+)-\$");
final RegExp _codeDefault = RegExp(
  r'(?:\?\?\s*|@Default\(\s*|(?:[cC]urrency|[cC]ountry|[rR]egion)\s*=\s*|'
  r"\b(?:country|region):\s*)'([A-Z]{2,3})'",
);
final RegExp _fixedChoice = RegExp(
  r"CurrencyChoice\(\s*currency:\s*'([A-Z]{3})'",
);
final RegExp _countryList = RegExp(r"\(\s*'[A-Z]{2}',\s*'[A-Z][a-z]");

/// Optimistic rows the server's answer replaces.
const Set<String> _optimisticIds = <String>{'optimistic', 'pending'};

/// The resolver every image URL goes through: it maps the dev seed's URL
/// form to the dev bundle, and the API only ever serves absolute URLs, so a
/// store build never takes those branches.
const String _seedResolver = 'lib/src/core/utils/seed_media.dart';

/// Scans the Dart sources under [root]/lib/src.
///
/// A prod path to sample data is any of: a file outside the fakes importing
/// `core/sample/`, a call to a `.sample()` factory, an API repository keeping
/// a fake `_fallback`, a fake class kept outside a `_fake.dart` file, a fake
/// built anywhere but as the default of a provider di.dart overrides, a dev
/// seed path (`/demo/`, `/social/`) or dev bundle path (`assets/seed/dev`),
/// a row the screen keeps without the server (a client id that is not
/// `optimistic-` or `pending-`), and a hard-coded currency, country or region
/// default, fixed currency choice, country list or per-currency table (rates,
/// price bands).
///
/// di.dart, prod_overrides.dart and the `_states.dart` files are the dev seam
/// and are not read:
/// prod_store_build_test.dart builds the store composition and fails on any
/// fake or state seam, and prod_env_policy.dart refuses every define that
/// turns one on.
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
        path == 'lib/src/app/prod_overrides.dart' ||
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
    final kept = <String>{};
    for (final match in _fakeClass.allMatches(source)) {
      kept.add(match.group(1)!);
      findings.add('$path keeps ${match.group(1)} outside a _fake.dart file');
    }
    for (final match in _fakeBuilt.allMatches(source)) {
      final before = source.substring(0, match.start);
      if (before.endsWith('factory ')) continue;
      // A constructor of a fake this file keeps (already reported).
      if (kept.contains(match.group(1)) &&
          RegExp(r'\n\s*(?:const\s+)?$').hasMatch(before)) {
        continue;
      }
      // The provider this fake is the default of: one declared before it in
      // the same statement.
      final names = _providerName.allMatches(before).toList();
      final last = names.isEmpty ? null : names.last;
      final name = last == null || before.substring(last.end).contains(';')
          ? null
          : last.group(1);
      if (name != null && overrides.contains('$name.overrideWith(')) continue;
      findings.add(
        name == null
            ? '$path builds ${match.group(1)}'
            : '$path defaults $name to ${match.group(1)}',
      );
    }
    if (path != _seedResolver) {
      for (final match in _seedPath.allMatches(source)) {
        findings.add('$path points at dev seed path ${match.group(1)}');
      }
      for (final match in _devBundle.allMatches(source)) {
        findings.add('$path points at dev bundle ${match.group(1)}');
      }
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
    for (final match in _fixedChoice.allMatches(source)) {
      findings.add('$path offers the fixed currency ${match.group(1)}');
    }
    if (_countryList.hasMatch(source)) {
      findings.add('$path hard-codes a country list');
    }
    if (_rateRow.allMatches(source).length > 1) {
      findings.add('$path hard-codes a per-currency table');
    }
  }
  return (scanned: scanned, findings: findings.toList()..sort());
}
