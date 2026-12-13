import 'dart:ui' show PointerDeviceKind;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The token set of [brightness], read the way the components read it.
AppColors colorsOf(Brightness brightness) =>
    brightness == Brightness.dark ? AppColors.dark : AppColors.light;

/// Pumps one design-system component on the ground colour inside the real
/// Light or Dark theme, without the app's providers.
Future<void> pumpComponent(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  TargetPlatform platform = TargetPlatform.android,
  Size size = const Size(400, 800),
  Alignment alignment = Alignment.center,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // Hover and focus rings only show in the pointer and keyboard highlight
  // mode; pin it so the state tests do not depend on the host platform.
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional;
  addTearDown(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic,
  );
  final base = brightness == Brightness.dark
      ? AppTheme.dark()
      : AppTheme.light();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(platform: platform),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Material(
        color: base.extension<AppColors>()!.bgGround,
        child: Align(alignment: alignment, child: child),
      ),
    ),
  );
}

/// Every [DecoratedBox] under the tree painting exactly [color].
Finder fillOf(Color color) => find.byWidgetPredicate(
  (widget) =>
      widget is DecoratedBox &&
      widget.decoration is BoxDecoration &&
      (widget.decoration as BoxDecoration).color == color,
);

/// The 2 px focus ring: a [DecoratedBox] with a [color] border, 2 px wide.
Finder focusRingOf(Color color) => find.byWidgetPredicate((widget) {
  if (widget is! DecoratedBox) return false;
  final decoration = widget.decoration;
  if (decoration is! BoxDecoration) return false;
  final border = decoration.border;
  return decoration.color == null &&
      border is Border &&
      border.top.color == color &&
      border.top.width == 2;
});

/// Moves a mouse pointer over [target] and returns the gesture.
Future<TestGesture> hoverOver(WidgetTester tester, Finder target) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: Offset.zero);
  addTearDown(gesture.removePointer);
  await tester.pump();
  await gesture.moveTo(tester.getCenter(target));
  await tester.pump(const Duration(milliseconds: 300));
  return gesture;
}

/// Presses (and holds) [target]; release with `up()`.
Future<TestGesture> pressDown(WidgetTester tester, Finder target) async {
  final gesture = await tester.startGesture(tester.getCenter(target));
  await tester.pump(const Duration(milliseconds: 300));
  return gesture;
}

/// Moves keyboard focus to the first focusable component (Tab), which is
/// what turns the focus ring on.
Future<void> tabFocus(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump(const Duration(milliseconds: 300));
}

/// True when [finder] sits under an [Opacity] of exactly [opacity].
bool dimmedTo(WidgetTester tester, Finder finder, double opacity) {
  final dim = find.ancestor(of: finder, matching: find.byType(Opacity));
  return dim.evaluate().any(
    (element) => (element.widget as Opacity).opacity == opacity,
  );
}
