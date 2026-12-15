// Token codegen: design/tokens/apparule.tokens.json →
// lib/src/core/theme/tokens/*.dart (mobile-implementation.md §7).
//
// The JSON artifact (pulled from the Figma `apparule/tokens` variable
// collection) is the reviewed source of truth; the Dart files this tool
// writes are generated output and never hand-edited. Run from
// mobile/flutter/:
//
//   dart tool/gen_tokens.dart
import 'dart:convert';
import 'dart:io';

const _defaultTokensPath = 'design/tokens/apparule.tokens.json';
const _outDir = 'lib/src/core/theme/tokens';
const _webGlassColors = <String>[
  'glass-bar',
  'glass-pill',
  'glass-rim',
  'glass-tint',
  'glass-edge',
  'overlay-shadow',
];
const _arabicFontFamily = 'IBM Plex Sans Arabic';
const _webCss = '../../web/src/design/language.generated.css';

void main(List<String> args) {
  final tokensPath = args.isNotEmpty ? args.first : _defaultTokensPath;
  final file = File(tokensPath);
  if (!file.existsSync()) {
    stderr.writeln('tokens file not found: $tokensPath');
    exitCode = 1;
    return;
  }
  final tokens = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  Directory(_outDir).createSync(recursive: true);

  _write('color_tokens.dart', _colorTokens(_section(tokens, 'color')));
  _write('type_tokens.dart', _typeTokens(_section(tokens, 'type')));
  _write('spacing_tokens.dart', _spacingTokens(_section(tokens, 'space')));
  _write('radius_tokens.dart', _radiusTokens(_section(tokens, 'radius')));
  _write('motion_tokens.dart', _motionTokens(_section(tokens, 'duration')));
  _write('z_tokens.dart', _zTokens(_section(tokens, 'z')));
  _write('layout_tokens.dart', _layoutTokens(_section(tokens, 'layout')));
  _write(
    'language_tokens.dart',
    _languageTokens(
      glass: _section(tokens, 'glass'),
      elevation: _section(tokens, 'elevation'),
      easing: _section(tokens, 'easing'),
      icon: _section(tokens, 'icon'),
      scroll: _section(tokens, 'scroll'),
    ),
  );
  _writeWebCss(tokens);
  stdout.writeln('tokens generated into $_outDir');
}

Map<String, dynamic> _section(Map<String, dynamic> tokens, String key) =>
    tokens[key]! as Map<String, dynamic>;

String _header(String source) =>
    '''
// GENERATED CODE — do not modify by hand.
//
// Source: design/tokens/apparule.tokens.json ($source), the one token
// source for Flutter and web (web: web/src/design/language.generated.css).
// Regenerate from mobile/flutter/ with: dart tool/gen_tokens.dart
''';

/// `bg-ground` → `bgGround`, `4` → `s4`, `2xl` → `r2xl` (digit-leading names
/// take [digitPrefix]).
String _fieldName(String token, {String digitPrefix = 's'}) {
  final parts = token.split('-');
  final buffer = StringBuffer(parts.first);
  for (final part in parts.skip(1)) {
    buffer.write(part[0].toUpperCase() + part.substring(1));
  }
  final name = buffer.toString();
  return RegExp('^[0-9]').hasMatch(name) ? '$digitPrefix$name' : name;
}

/// A hex colour in the case the committed web CSS uses (upper case), whatever
/// case the tokens JSON holds, so a local run and CI write the same bytes.
String cssHex(String hex) => hex.toUpperCase();

/// `#RRGGBB` → `0xFFRRGGBB`; `#RRGGBBAA` → `0xAARRGGBB`.
String _colorHex(String hex) {
  final digits = hex.substring(1).toUpperCase();
  if (digits.length == 8) {
    return '0x${digits.substring(6)}${digits.substring(0, 6)}';
  }
  return '0xFF$digits';
}

String _colorTokens(Map<String, dynamic> colors) {
  final buffer = StringBuffer(_header('color'))
    ..writeln("import 'dart:ui';")
    ..writeln();
  for (final mode in ['light', 'dark']) {
    final className =
        'AppColorTokens${mode[0].toUpperCase()}${mode.substring(1)}';
    buffer
      ..writeln(
        '/// ${mode[0].toUpperCase()}${mode.substring(1)}-mode color '
        'tokens (Figma file A Foundations).',
      )
      ..writeln('abstract final class $className {');
    colors.forEach((token, value) {
      final hex = (value as Map<String, dynamic>)[mode]! as String;
      buffer.writeln(
        '  static const Color ${_fieldName(token)} = '
        'Color(${_colorHex(hex)});',
      );
    });
    buffer
      ..writeln('}')
      ..writeln();
  }
  return buffer.toString();
}

String _spacingTokens(Map<String, dynamic> space) {
  final buffer = StringBuffer(_header('space'))
    ..writeln(
      '/// Spacing scale — the Figma space/N variables, named by pixel value.',
    )
    ..writeln('abstract final class AppSpaceTokens {');
  space.forEach((token, value) {
    buffer.writeln('  static const double ${_fieldName(token)} = $value;');
  });
  buffer.writeln('}');
  return buffer.toString();
}

String _radiusTokens(Map<String, dynamic> radius) {
  final buffer = StringBuffer(_header('radius'))
    ..writeln('/// Radii — the Figma radius/* variables.')
    ..writeln('abstract final class AppRadiusTokens {');
  radius.forEach((token, value) {
    buffer.writeln(
      '  static const double ${_fieldName(token, digitPrefix: 'r')} = $value;',
    );
  });
  buffer.writeln('}');
  return buffer.toString();
}

String _typeTokens(Map<String, dynamic> type) {
  final buffer = StringBuffer(_header('type'))
    ..writeln("import 'package:flutter/painting.dart';")
    ..writeln()
    ..writeln(
      '/// Text styles — the Figma text styles; colour is applied by the',
    )
    ..writeln('/// consumer, letter spacing is 0 everywhere.')
    ..writeln('abstract final class AppTypeTokens {');
  type.forEach((token, value) {
    final style = value as Map<String, dynamic>;
    final size = style['size'];
    final line = style['line'];
    buffer
      ..writeln('  static const TextStyle ${_fieldName(token)} = TextStyle(')
      ..writeln("    fontFamily: '${style['family']}',")
      ..writeln("    fontFamilyFallback: <String>['$_arabicFontFamily'],")
      ..writeln('    fontSize: $size,')
      ..writeln(
        '    fontWeight: '
        'FontWeight.w${style['weight-mobile'] ?? style['weight']},',
      )
      ..writeln('    height: $line / $size,')
      ..writeln('    letterSpacing: 0,')
      ..writeln('    leadingDistribution: TextLeadingDistribution.even,')
      ..writeln('  );');
  });
  buffer.writeln('}');
  return buffer.toString();
}

String _motionTokens(Map<String, dynamic> duration) {
  final buffer = StringBuffer(_header('duration'))
    ..writeln('/// Motion durations, kept from the previous design.')
    ..writeln('abstract final class AppDurationTokens {');
  duration.forEach((token, value) {
    buffer.writeln(
      '  static const Duration ${_fieldName(token)} = '
      'Duration(milliseconds: $value);',
    );
  });
  buffer.writeln('}');
  return buffer.toString();
}

String _zTokens(Map<String, dynamic> z) {
  final buffer = StringBuffer(_header('z'))
    ..writeln('/// Z-index layers, kept from the previous design.')
    ..writeln('abstract final class AppZTokens {');
  z.forEach((token, value) {
    buffer.writeln('  static const double ${_fieldName(token)} = $value;');
  });
  buffer.writeln('}');
  return buffer.toString();
}

String _layoutTokens(Map<String, dynamic> layout) {
  final buffer = StringBuffer(_header('layout'))
    ..writeln(
      '/// Layout — the room around things: page margins, section gaps, row and',
    )
    ..writeln('/// control heights, and the floating bar geometry.')
    ..writeln('abstract final class AppLayoutTokens {');
  layout.forEach((token, value) {
    final type = value is int && token.endsWith('lines') ? 'int' : 'double';
    buffer.writeln('  static const $type ${_fieldName(token)} = $value;');
  });
  buffer.writeln('}');
  return buffer.toString();
}

String _languageTokens({
  required Map<String, dynamic> glass,
  required Map<String, dynamic> elevation,
  required Map<String, dynamic> easing,
  required Map<String, dynamic> icon,
  required Map<String, dynamic> scroll,
}) {
  final buffer = StringBuffer(_header('glass, elevation, easing, icon, scroll'))
    ..writeln("import 'package:flutter/animation.dart';")
    ..writeln();
  void doubles(String className, String doc, Map<String, dynamic> section) {
    buffer
      ..writeln('/// $doc')
      ..writeln('abstract final class $className {');
    section.forEach((token, value) {
      buffer.writeln('  static const double ${_fieldName(token)} = $value;');
    });
    buffer
      ..writeln('}')
      ..writeln();
  }

  doubles(
    'AppGlassTokens',
    'Glass material: blur sigma, saturation, rim.',
    glass,
  );
  doubles('AppElevationTokens', 'Floating and resting shadows.', elevation);
  doubles('AppIconTokens', 'Icon sizes.', icon);
  doubles(
    'AppScrollTokens',
    'Bar scroll: distances in dp, scale a ratio, velocity in dp per second.',
    scroll,
  );
  buffer
    ..writeln('/// Motion curves, shared with the web `--ap-ease-*` variables.')
    ..writeln('abstract final class AppEasingTokens {');
  easing.forEach((token, value) {
    final p = (value as List<dynamic>).join(', ');
    buffer.writeln('  static const Cubic ${_fieldName(token)} = Cubic($p);');
  });
  buffer.writeln('}');
  return buffer.toString();
}

/// The web half of the one token source: every non-colour token as a CSS
/// custom property, read from the same JSON (colours stay in tokens.css and
/// are compared with the JSON by a web test).
void _writeWebCss(Map<String, dynamic> tokens) {
  final b = StringBuffer(
    '/* GENERATED CODE — do not modify by hand.\n'
    ' * Source: mobile/flutter/design/tokens/apparule.tokens.json\n'
    ' * Regenerate from mobile/flutter/ with: dart tool/gen_tokens.dart */\n'
    ':root {\n',
  );
  // Lengths are px; counts, ratios, alphas and velocities are unitless.
  String unit(String token) =>
      RegExp(
        r'(lines|saturation|alpha|preroll|flick-speed|scale|ratio-ios)$',
      ).hasMatch(token)
      ? ''
      : 'px';
  void px(String prefix, Map<String, dynamic> section) {
    section.forEach((token, value) {
      b.writeln('  --ap-$prefix-$token: $value${unit(token)};');
    });
  }

  px('space', _section(tokens, 'space'));
  px('layout', _section(tokens, 'layout'));
  final radius = _section(tokens, 'radius');
  px('radius', radius);
  b
    ..writeln('  --ap-radius-card: ${radius['md']}px;')
    ..writeln('  --ap-radius-pill: ${radius['full']}px;');
  _section(tokens, 'duration').forEach((token, value) {
    b.writeln('  --ap-duration-$token: ${value}ms;');
  });
  _section(tokens, 'easing').forEach((token, value) {
    final curve = (value as List<dynamic>).join(', ');
    b.writeln('  --ap-ease-$token: cubic-bezier($curve);');
  });
  _section(tokens, 'z').forEach((token, value) {
    b.writeln('  --ap-z-$token: $value;');
  });
  px('glass', _section(tokens, 'glass'));
  px('elevation', _section(tokens, 'elevation'));
  px('icon', _section(tokens, 'icon'));
  px('scroll', _section(tokens, 'scroll'));
  _section(tokens, 'type').forEach((token, value) {
    final style = value as Map<String, dynamic>;
    b
      ..writeln('  --ap-type-$token-size: ${style['size']}px;')
      ..writeln('  --ap-type-$token-line: ${style['line']}px;')
      ..writeln('  --ap-type-$token-weight: ${style['weight']};');
  });
  b.writeln('}');
  // The glass colours are new to the web, so they come from the JSON in both
  // themes (the older web colours stay in tokens.css).
  final colors = _section(tokens, 'color');
  String glass(String mode, {String indent = '  '}) {
    final lines = <String>[];
    for (final token in _webGlassColors) {
      final value = (colors[token]! as Map<String, dynamic>)[mode];
      lines.add(
        '$indent--ap-${token.replaceFirst('overlay-', '')}: '
        '${cssHex(value as String)};',
      );
    }
    return lines.join('\n');
  }

  b
    ..writeln(':root {\n${glass('light')}\n}')
    ..writeln('[data-theme="dark"] {\n${glass('dark')}\n}')
    ..writeln(
      '@media (prefers-color-scheme: dark) {\n'
      '  :root:not([data-theme="light"]) {\n'
      '${glass('dark', indent: '    ')}\n'
      '  }\n'
      '}',
    );
  File(_webCss).writeAsStringSync('${b.toString().trimRight()}\n');
  stdout.writeln('  wrote $_webCss');
}

void _write(String fileName, String contents) {
  // Exactly one trailing newline (eol_at_end_of_file over generated files).
  final normalized = '${contents.trimRight()}\n';
  File('$_outDir/$fileName').writeAsStringSync(normalized);
  stdout.writeln('  wrote $_outDir/$fileName');
}
