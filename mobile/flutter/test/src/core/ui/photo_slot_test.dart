import 'dart:typed_data';

import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/media_frame.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppPhotoSlot', () {
    for (final brightness in Brightness.values) {
      testWidgets('empty slot paints the raised fill (${brightness.name})', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const AppPhotoSlot(width: 320),
          brightness: brightness,
        );
        expect(find.byType(Image), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == colors.bgRaised,
          ),
          findsOneWidget,
        );
        expect(tester.getSize(find.byType(AppPhotoSlot)), const Size(320, 360));
      });
    }

    testWidgets('shows a cover-fitted image and paints children over it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        AppPhotoSlot(
          width: 100,
          height: 120,
          image: MemoryImage(_pixel),
          semanticLabel: 'Front photo',
          child: const Positioned(left: 4, top: 4, child: Text('Front')),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.fit, BoxFit.cover);
      expect(find.text('Front'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Front photo')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('radius defaults to the large corner and can be overridden', (
      tester,
    ) async {
      await pumpComponent(tester, const AppPhotoSlot(width: 100, height: 100));
      expect(
        tester.widget<ClipRRect>(find.byType(ClipRRect)).borderRadius,
        BorderRadius.circular(16),
      );
      await pumpComponent(
        tester,
        const AppPhotoSlot(width: 100, height: 100, radius: 8),
      );
      expect(
        tester.widget<ClipRRect>(find.byType(ClipRRect)).borderRadius,
        BorderRadius.circular(8),
      );
    });
  });

  group('AppMediaFrame', () {
    testWidgets('places a neutral badge at the bottom left', (tester) async {
      await pumpComponent(
        tester,
        const AppMediaFrame(badgeLabel: 'Made to Measure', width: 320),
      );
      final badge = tester.widget<AppBadge>(find.byType(AppBadge));
      expect(badge.kind, AppBadgeKind.neutral);
      expect(badge.label, 'Made to Measure');
      final frame = tester.getRect(find.byType(AppMediaFrame));
      final chip = tester.getRect(find.byType(AppBadge));
      expect(chip.left - frame.left, 12);
      expect(frame.bottom - chip.bottom, 12);
      expect(frame.height, 384);
    });
  });
}

/// A 1x1 transparent PNG.
final Uint8List _pixel = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
  0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
]);
