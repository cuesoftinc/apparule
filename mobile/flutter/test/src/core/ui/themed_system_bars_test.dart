import 'package:apparule/src/core/ui/themed_system_bars.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<SystemUiOverlayStyle> styleFor(
    WidgetTester tester,
    Brightness brightness,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        builder: (context, child) => ThemedSystemBars(child: child!),
        home: const SizedBox.expand(),
      ),
    );
    return tester
        .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
        )
        .value;
  }

  testWidgets('Light theme gets dark status icons', (tester) async {
    final style = await styleFor(tester, Brightness.light);
    expect(style.statusBarIconBrightness, Brightness.dark);
    expect(style.statusBarBrightness, Brightness.light);
  });

  testWidgets('Dark theme gets light status icons', (tester) async {
    final style = await styleFor(tester, Brightness.dark);
    expect(style.statusBarIconBrightness, Brightness.light);
  });
}
