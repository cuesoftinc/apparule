import 'dart:ui' show PointerDeviceKind;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_frame.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive_helpers.dart';

const int _rows = 60;
const List<Size> _windows = <Size>[
  Size(744, 1133),
  Size(1133, 744),
  Size(834, 1194),
];

class _Harness {
  _Harness(this.controller, this.picked);

  final ScrollController controller;
  final List<AdaptiveDestination> picked;
}

Future<_Harness> _pump(WidgetTester tester, Size size) async {
  useWindow(tester, size);
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional;
  addTearDown(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic,
  );
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final picked = <AdaptiveDestination>[];
  final spec = adaptiveSpecFor('/', WindowClass.of(size));
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.light().copyWith(platform: TargetPlatform.iOS),
      home: Material(
        child: AdaptiveFrame(
          spec: spec,
          platform: AppPlatform.ios,
          rail: Align(
            alignment: Alignment.centerLeft,
            child: AppSideRail(
              active: AdaptiveDestination.home,
              platform: AppPlatform.ios,
              onSelect: picked.add,
            ),
          ),
          child: ListView.builder(
            controller: controller,
            itemCount: _rows,
            itemBuilder: (context, index) => SizedBox(
              key: ValueKey<int>(index),
              height: 120,
              child: Text('row $index'),
            ),
          ),
        ),
      ),
    ),
  );
  return _Harness(controller, picked);
}

void main() {
  for (final size in _windows) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';
    group('iPad gestures at $name', () {
      testWidgets('a tap reaches every rail item and none is hidden', (
        tester,
      ) async {
        final h = await _pump(tester, size);
        const labels = <String>[
          'Home',
          'Discover',
          'Measure',
          'Reels',
          'Messages',
          'Notifications',
          'Create',
          'You',
        ];
        for (final label in labels) {
          final rect = tester.getRect(find.bySemanticsLabel(label));
          expect(rect.bottom, lessThanOrEqualTo(size.height), reason: label);
          await tester.tapAt(rect.center);
          await tester.pump();
        }
        expect(h.picked, AdaptiveDestination.values);
      });

      testWidgets('dragging the column scrolls it and back restores it', (
        tester,
      ) async {
        final h = await _pump(tester, size);
        final column = tester.getRect(find.byType(ListView));
        await tester.dragFrom(column.center, const Offset(0, -400));
        await tester.pump();
        expect(h.controller.offset, inInclusiveRange(350, 400));
        await tester.dragFrom(column.center, const Offset(0, 450));
        await tester.pumpAndSettle();
        expect(h.controller.offset, 0);
      });

      testWidgets('a fling runs on and the list scrolls to its end and back', (
        tester,
      ) async {
        final h = await _pump(tester, size);
        final column = tester.getRect(find.byType(ListView));
        await tester.flingFrom(column.center, const Offset(0, -600), 3000);
        await tester.pumpAndSettle();
        expect(h.controller.offset, greaterThan(600));
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<int>(_rows - 1)),
          300,
          scrollable: find.byType(Scrollable),
        );
        await tester.pumpAndSettle();
        expect(
          h.controller.offset,
          closeTo(h.controller.position.maxScrollExtent, 1),
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<int>(0)),
          -300,
          scrollable: find.byType(Scrollable),
        );
        await tester.pumpAndSettle();
        expect(h.controller.offset, closeTo(0, 1));
      });

      testWidgets('a drag that starts on the rail never scrolls the column', (
        tester,
      ) async {
        final h = await _pump(tester, size);
        final home = tester.getRect(find.bySemanticsLabel('Home'));
        await tester.dragFrom(home.center, const Offset(0, -300));
        await tester.pump();
        expect(h.controller.offset, 0);
      });

      testWidgets('a swipe in the margin beside the column leaves it still', (
        tester,
      ) async {
        final h = await _pump(tester, size);
        final column = tester.getRect(find.byType(ListView));
        final margin = Offset(column.right + 10, size.height / 2);
        await tester.dragFrom(margin, const Offset(0, -300));
        await tester.pump();
        expect(h.controller.offset, 0);
      });

      testWidgets('hover, keyboard focus and Enter work on a rail item', (
        tester,
      ) async {
        final h = await _pump(tester, size);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(find.bySemanticsLabel('Reels')));
        await tester.pump();
        expect(
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
          SystemMouseCursors.click,
        );
        await mouse.moveTo(Offset.zero);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(h.picked, <AdaptiveDestination>[AdaptiveDestination.home]);
      });
    });
  }
}
