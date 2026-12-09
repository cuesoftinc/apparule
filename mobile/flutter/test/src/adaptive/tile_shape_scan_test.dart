import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// R34: every grid and card list keeps one tile shape at every width; a
/// bigger screen gets more or wider columns, never a new shape. This scans
/// the source of lib for a tile, card or cover whose ratio depends on the
/// width or the window class, and for a landscape ratio outside the named
/// frames. It fails on the first instance of each class, listing them all.
typedef _Source = ({String path, String text});

/// A Dart file of lib without its comments, lines kept.
String _uncommented(String text) =>
    text.replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');

List<_Source> _libSources() => <_Source>[
  for (final entity in Directory('lib/src').listSync(recursive: true))
    if (entity is File &&
        entity.path.endsWith('.dart') &&
        !entity.path.endsWith('.g.dart') &&
        !entity.path.endsWith('.freezed.dart'))
      (path: entity.path, text: _uncommented(entity.readAsStringSync())),
];

int _lineOf(String text, int offset) =>
    '\n'.allMatches(text.substring(0, offset)).length + 1;

/// The expression after the `name:` at [start] up to the comma or closing
/// bracket that ends the argument.
String _argument(String text, int start) {
  var depth = 0;
  for (var i = start; i < text.length; i++) {
    final c = text[i];
    if (c == '(' || c == '[' || c == '{') depth++;
    if (c == ')' || c == ']' || c == '}') {
      if (depth == 0) return text.substring(start, i).trim();
      depth--;
    }
    if (c == ',' && depth == 0) return text.substring(start, i).trim();
  }
  return text.substring(start).trim();
}

/// Every `name:` argument of lib as `path:line` and its expression.
List<({String at, String path, String expression})> _arguments(
  List<_Source> sources,
  String name,
) => <({String at, String path, String expression})>[
  for (final src in sources)
    for (final m in RegExp('\\b$name\\s*:').allMatches(src.text))
      (
        at: '${src.path}:${_lineOf(src.text, m.start)}',
        path: src.path,
        expression: _argument(src.text, m.end),
      ),
];

/// What a ratio must never be read from.
final RegExp _widthDependent = RegExp(
  'windowClass|isCompact|isExpanded|isLandscape|isTablet|MediaQuery|'
  r'maxWidth|\.width\b|\bwide\b|\bcompact\b|LayoutBuilder|\?[^:]*:',
);

/// The landscape ratios (wider than high) that are not tiles, cards or
/// covers of a list: each with its reason. Each must be found, so a stale
/// entry fails.
const Map<String, String> _landscapeFrames = <String, String>{
  'lib/src/core/ui/event_header.dart':
      "the event page's own hero band (393 by 220) across the top of the "
      'detail page, a header and not a card of a list',
  'lib/src/features/live_events/presentation/event_screen.dart':
      "the event page's loading hero band, the same 393 by 220 as the page "
      'it stands for',
  'lib/src/features/live_events/presentation/go_live_screen.dart':
      "the Go Live setup's camera preview frame, a capture frame",
};

double? _literalRatio(String expression) {
  final fraction = RegExp(
    r'^(\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)$',
  ).firstMatch(expression);
  if (fraction != null) {
    return double.parse(fraction.group(1)!) / double.parse(fraction.group(2)!);
  }
  return double.tryParse(expression);
}

void main() {
  late List<_Source> sources;
  setUpAll(() => sources = _libSources());

  test('the scan reads lib', () {
    expect(sources.length, greaterThan(300));
    expect(_arguments(sources, 'aspectRatio').length, greaterThan(15));
  });

  test('no aspect ratio is read from the width or the window class', () {
    final found = <String>[
      for (final name in <String>['aspectRatio', 'childAspectRatio'])
        for (final a in _arguments(sources, name))
          if (_widthDependent.hasMatch(a.expression))
            '${a.at}: $name: ${a.expression}',
    ];
    expect(found, isEmpty, reason: 'a tile shape that follows the width');
  });

  test('every grid delegate takes photoGridTileAspect, and no extent', () {
    final ratios = _arguments(sources, 'childAspectRatio');
    expect(ratios, isNotEmpty);
    final wrong = <String>[
      for (final a in ratios)
        if (a.expression != 'photoGridTileAspect') '${a.at}: ${a.expression}',
    ];
    expect(wrong, isEmpty);
    expect(_arguments(sources, 'mainAxisExtent'), isEmpty);
    expect(_arguments(sources, 'maxCrossAxisExtent'), isEmpty);
  });

  test('no ratio is a ternary or a sum of the window', () {
    final found = <String>[
      for (final src in sources)
        for (final m in RegExp(
          r'\b\w*[Aa]spect\w*\s*[:=][^;\n]*\b'
          r'(isCompact|isExpanded|isLandscape|isTablet|wide|compact)\b[^;\n]*'
          r'\?',
        ).allMatches(src.text))
          '${src.path}:${_lineOf(src.text, m.start)}',
    ];
    expect(found, isEmpty);
  });

  test('the width-following shape names of the old live pages are gone', () {
    const banned = <String>[
      'wideCoverAspect',
      'widestTileAspect',
      'liveTileAspect',
      'phoneTileHeight',
      'weekCoverHeight',
      'coverHeight',
      'runwayWeekColumns',
    ];
    final found = <String>[
      for (final src in sources)
        for (final name in banned)
          if (src.text.contains(name)) '${src.path}: $name',
    ];
    expect(found, isEmpty);
  });

  test('a card height is never worked out from the width of its cell', () {
    // A height written as the width times or over a number is a fixed
    // ratio only when the number is fixed; the live tiles and cards take
    // theirs from portraitCardAspect, never from a window.
    final found = <String>[
      for (final src in sources)
        for (final m in RegExp(
          r'(?<![.\w])height\s*:\s*[^,;\n]*\b(?:width|maxWidth|w)\s*[/*]',
        ).allMatches(src.text))
          if (!src.path.endsWith('post_detail_screen.dart'))
            '${src.path}:${_lineOf(src.text, m.start)}',
    ];
    expect(found, isEmpty);
  });

  test('no tile, card or cover is landscape but the named frames', () {
    final landscape = <String, int>{};
    final unnamed = <String>[];
    for (final a in _arguments(sources, 'aspectRatio')) {
      final ratio = _literalRatio(a.expression);
      if (ratio == null || ratio <= 1) continue;
      if (_landscapeFrames.containsKey(a.path)) {
        landscape[a.path] = (landscape[a.path] ?? 0) + 1;
      } else {
        unnamed.add('${a.at}: ${a.expression}');
      }
    }
    expect(unnamed, isEmpty, reason: 'a landscape tile, card or cover');
    expect(
      landscape.keys.toSet(),
      _landscapeFrames.keys.toSet(),
      reason: 'every named landscape frame is still there',
    );
  });

  test('the cards and tiles take their shape from portraitCardAspect', () {
    String read(String path) => sources.firstWhere((s) => s.path == path).text;
    final cards = read('lib/src/core/ui/event_card.dart');
    expect(
      'aspectRatio: portraitCardAspect'.allMatches(cards).length,
      greaterThanOrEqualTo(3),
      reason: 'the event card, the week card and their skeletons',
    );
    final tile = read('lib/src/core/ui/live_tile.dart');
    expect(tile, contains('width / portraitCardAspect'));
    expect(
      RegExp(
        r'\bconst\s+double\s+portraitCardAspect\s*=\s*3\s*/\s*4;',
      ).hasMatch(read('lib/src/core/ui/reel_grid_tile.dart')),
      isTrue,
    );
  });
}
