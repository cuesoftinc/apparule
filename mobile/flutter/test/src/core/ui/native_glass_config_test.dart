import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:cupertino_native_better/cupertino_native_better.dart'
    show CNGlassAppearance;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (theme, expected) in <(ThemeData, CNGlassAppearance)>[
    (AppTheme.dark(), CNGlassAppearance.dark),
    (AppTheme.light(), CNGlassAppearance.light),
  ]) {
    testWidgets('native glass follows the ${theme.brightness.name} theme', (
      tester,
    ) async {
      late CNGlassAppearance seen;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) {
              seen = nativeGlassConfig(context).appearance;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(seen, expected);
    });
  }
}
