import 'package:flutter_test/flutter_test.dart';

import 'ui_standard_baseline.dart';
import 'ui_standard_scan.dart';

/// The app UI standard as build checks: one boxed field, one filled primary
/// per group with outline secondaries side by side, one 44 px button,
/// standard parts instead of raw controls, and tokens instead of literals.
/// Off-token literals that remain (media overlays, brand art, fixed art
/// boxes) are frozen per file in `ui_standard_baseline.dart`: a count may
/// fall, never rise, and an on-scale spacing or radius literal never passes.
void main() {
  late final Map<String, String> sources;
  setUpAll(() => sources = loadSources());

  List<Finding> run(Map<String, String> src, [String? rule]) => <Finding>[
    for (final f in scanAll(src))
      if (rule == null || f.rule.startsWith(rule)) f,
  ];

  test('the scan reads the whole tree', () {
    expect(sources.length, greaterThan(500));
    expect(sources['core/ui/button.dart'], isNotNull);
  });

  for (final rule in <String>[
    'B1',
    'B2',
    'B3',
    'B4',
    'B5',
    'B6',
    'B7',
    'C1',
    'F2',
    'I1',
  ]) {
    test('no $rule finding in the app', () {
      expect(run(sources, rule).map((f) => '$f'), isEmpty);
    });
  }

  test('no screen builds a raw text field outside the named baseline', () {
    final over = <String>[];
    final counts = <String, int>{};
    for (final f in run(sources, 'F1')) {
      final key = '${f.file}|${f.rule}';
      counts[key] = (counts[key] ?? 0) + 1;
    }
    counts.forEach((key, n) {
      if (n > (uiStandardBaseline[key] ?? 0)) over.add('$key: $n');
    });
    expect(over, isEmpty);
  });

  test('colour, spacing and radius literals never rise past the baseline', () {
    final counts = <String, int>{};
    final onScale = <String>[];
    for (final f in run(sources, 'T')) {
      final key = '${f.file}|${f.rule}';
      counts[key] = (counts[key] ?? 0) + 1;
      if (f.detail.contains('on scale')) onScale.add('$f');
    }
    final over = <String>[
      for (final e in counts.entries)
        if (e.value > (uiStandardBaseline[e.key] ?? 0)) '${e.key}: ${e.value}',
    ];
    expect(onScale, isEmpty, reason: 'use AppSpaceTokens / AppRadiusTokens');
    expect(over, isEmpty);
  });

  test('every public widget class name is declared once', () {
    final seen = <String, String>{};
    final dup = <String>[];
    final re = RegExp(
      r'^(?:abstract |final )?class ([A-Z]\w*)',
      multiLine: true,
    );
    sources.forEach((file, text) {
      for (final m in re.allMatches(text)) {
        final name = m.group(1)!;
        if (seen.containsKey(name)) dup.add('$name: ${seen[name]} and $file');
        seen[name] = file;
      }
    });
    expect(dup, isEmpty);
  });

  test('superseded parts stay deleted', () {
    final banned = RegExp(
      r'UnderlineSelect|ButtonKind\.(tonal|quiet|link|gradientPrimary)\b|'
      r'ButtonSize\.profile',
    );
    final hits = <String>[
      for (final e in sources.entries)
        if (banned.hasMatch(e.value)) e.key,
    ];
    expect(hits, isEmpty);
  });

  group('each rule fires on a planted violation', () {
    String wrap(String body) => 'class X { Widget build() => $body; }';
    Map<String, String> one(String body) => <String, String>{
      'features/x/x.dart': wrap(body),
    };

    test('B1 two primaries', () {
      expect(
        run(
          one('Column(children: [Button(label: "a"), Button(label: "b")])'),
          'B1',
        ),
        isNotEmpty,
      );
    });
    test('B2 three stacked', () {
      const b = 'Button(label: "a", kind: ButtonKind.secondary)';
      expect(run(one('Column(children: [$b, $b, $b])'), 'B2'), isNotEmpty);
    });
    test('B3 stacked secondaries', () {
      const b = 'Button(label: "a", kind: ButtonKind.secondary)';
      expect(run(one('Column(children: [$b, $b])'), 'B3'), isNotEmpty);
      expect(run(one('Row(children: [$b, $b])'), 'B3'), isEmpty);
    });
    test('B4 mixed sizes', () {
      expect(
        run(
          one(
            'Row(children: [Button(label: "a", kind: ButtonKind.secondary), '
            'Button(label: "b", kind: ButtonKind.secondary, '
            'size: ButtonSize.sm)])',
          ),
          'B4',
        ),
        isNotEmpty,
      );
    });
    test('B6 field beside a button', () {
      expect(
        run(one('Row(children: [AppTextField(), Button(label: "a")])'), 'B6'),
        isNotEmpty,
      );
      expect(
        run(
          one(
            'Row(children: [AppTextField(), '
            'Button(label: "a", matchField: true)])',
          ),
          'B6',
        ),
        isEmpty,
      );
    });
    test('B7 oversized button', () {
      expect(
        run(one('SizedBox(height: 56, child: Button(label: "a"))'), 'B7'),
        isNotEmpty,
      );
    });
    test('C1 raw control', () {
      expect(run(one('ElevatedButton(onPressed: null)'), 'C1'), isNotEmpty);
      expect(run(one('CircularProgressIndicator()'), 'C1'), isNotEmpty);
    });
    test('F1 and F2 fields', () {
      expect(run(one('TextField()'), 'F1'), isNotEmpty);
      expect(run(one('UnderlineSelect()'), 'F2'), isNotEmpty);
    });
    test('I1 icon package outside app_icons', () {
      const imp = "import 'package:phosphor_flutter/phosphor_flutter.dart';";
      expect(run(<String, String>{'features/x/x.dart': imp}, 'I1'), isNotEmpty);
      expect(
        run(<String, String>{
          'core/ui/y.dart': "import 'package:lucide_icons_flutter/l.dart';",
        }, 'I1'),
        isNotEmpty,
      );
      expect(run(<String, String>{iconVocabularyFile: imp}, 'I1'), isEmpty);
    });
    test('T literals', () {
      expect(run(one('SizedBox(height: 8)'), 'T2'), isNotEmpty);
      expect(run(one('Color(0xFF123456)'), 'T1'), isNotEmpty);
      expect(run(one('BorderRadius.circular(12)'), 'T3'), isNotEmpty);
    });
  });
}
