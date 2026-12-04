import 'dart:typed_data';

import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/media_frame.dart';
import 'package:apparule/src/core/ui/runway_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

/// A 1x1 transparent PNG.
final ImageProvider _photo = MemoryImage(
  Uint8List.fromList(<int>[
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
    0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
  ]),
);

void main() {
  group('AppRunwayTile', () {
    for (final brightness in Brightness.values) {
      testWidgets('draws the badge, play cue and length on the ground '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          SizedBox(
            width: 353,
            height: 412,
            child: AppRunwayTile(
              image: _photo,
              badgeLabel: 'Runway Walk',
              duration: '0:12',
            ),
          ),
          brightness: brightness,
        );
        expect(find.text('Runway Walk'), findsOneWidget);
        expect(find.text('0:12'), findsOneWidget);
        expect(
          tester.getSize(find.byType(AppRunwayTile)),
          const Size(353, 412),
        );
        expect(fillOf(colors.bgSurface), findsOneWidget);
        // The cue pill and the neutral badge both sit on the ground.
        expect(fillOf(colors.bgGround), findsNWidgets(2));
        // The 34 of 56 progress and its 56 px track.
        expect(
          tester.getSize(
            find.byWidgetPredicate(
              (w) => w is ColoredBox && w.color == colors.accentDefault,
            ),
          ),
          const Size(34, 4),
        );
      });
    }
  });

  group('AppMediaFrame badges', () {
    testWidgets('takes the Badge kind of its instance', (tester) async {
      await pumpComponent(
        tester,
        const AppMediaFrame(
          badgeLabel: 'Fits You',
          badgeKind: AppBadgeKind.fitsYou,
          width: 320,
        ),
      );
      expect(
        tester.widget<AppBadge>(find.byType(AppBadge)).kind,
        AppBadgeKind.fitsYou,
      );
    });

    testWidgets('hides the badge without a label', (tester) async {
      await pumpComponent(tester, const AppMediaFrame(width: 320));
      expect(find.byType(AppBadge), findsNothing);
    });
  });
}
