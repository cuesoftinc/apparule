import 'dart:ui';

import 'package:apparule/src/features/body/presentation/your_body_stage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const figure = Rect.fromLTWH(15, 43, 200, 327);

  test('a ring anchor lands on the figure where the picture is cover-fit', () {
    final same = anchorInStage(const Offset(0.5, 0.25), 200 / 327, figure);
    expect(same.dx, closeTo(115, 1e-9));
    expect(same.dy, closeTo(43 + 0.25 * 327, 1e-9));
    // A picture wider than the slot is cropped to its middle: its quarter
    // mark lands left of the slot's middle by the cropped picture's scale.
    final wide = anchorInStage(const Offset(0.75, 0.5), 940 / 1340, figure);
    const shown = (940 / 1340) * 327;
    expect(wide.dx, closeTo(115 + 0.25 * shown, 1e-9));
  });

  test('each leader runs from its ring to its read-out, turning apart', () {
    final starts = <Offset>[
      anchorInStage(const Offset(0.64, 0.29), 0.612, figure),
      anchorInStage(const Offset(0.63, 0.37), 0.612, figure),
      anchorInStage(const Offset(0.68, 0.51), 0.612, figure),
    ];
    const ends = <Offset>[
      Offset(224.6, 111.82),
      Offset(224.6, 211.38),
      Offset(224.6, 255.39),
    ];
    final leaders = anchoredLeaders(starts, ends);
    for (var i = 0; i < leaders.length; i++) {
      expect(leaders[i].first, starts[i]);
      expect(leaders[i].last, ends[i]);
      expect(leaders[i][1].dx, greaterThan(starts[i].dx));
    }
    final turns = <double>{for (final leader in leaders) leader[1].dx};
    expect(turns, hasLength(leaders.length));
  });
}
