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
  stdout.writeln('tokens generated into $_outDir');
}

Map<String, dynamic> _section(Map<String, dynamic> tokens, String key) =>
    tokens[key]! as Map<String, dynamic>;

String _header(String source) =>
    '''
// GENERATED CODE — do not modify by hand.
//
// Source: design/tokens/apparule.tokens.json ($source), read from the
// Figma file A Foundations frames.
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
      ..writeln('    fontSize: $size,')
      ..writeln('    fontWeight: FontWeight.w${style['weight']},')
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
    ..writeln(
      '/// Motion durations, kept from the previous design.',
    )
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
    ..writeln(
      '/// Z-index layers, kept from the previous design.',
    )
    ..writeln('abstract final class AppZTokens {');
  z.forEach((token, value) {
    buffer.writeln('  static const double ${_fieldName(token)} = $value;');
  });
  buffer.writeln('}');
  return buffer.toString();
}

void _write(String fileName, String contents) {
  // Exactly one trailing newline (eol_at_end_of_file over generated files).
  final normalized = '${contents.trimRight()}\n';
  File('$_outDir/$fileName').writeAsStringSync(normalized);
  stdout.writeln('  wrote $_outDir/$fileName');
}
