import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

/// The five widths the layout tests run at, as (width, height) in points:
/// phone, iPad mini portrait, iPad 11 inch portrait, iPad mini landscape,
/// iPad 11 inch landscape.
const List<({String name, Size size})> adaptiveSizes =
    <({String name, Size size})>[
      (name: '375', size: Size(375, 812)),
      (name: '744', size: Size(744, 1133)),
      (name: '834', size: Size(834, 1194)),
      (name: '1133', size: Size(1133, 744)),
      (name: '1194', size: Size(1194, 834)),
    ];

/// Sets the test window to [size] at 1x pixels and [textScale], undone at the
/// end of the test.
void useWindow(WidgetTester tester, Size size, {double textScale = 1}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
}
