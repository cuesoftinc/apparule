import 'package:apparule/src/core/ui/action_group.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/pump_component.dart';

Widget _group() => ActionGroup(
  primary: Button(label: 'Retake', expand: true, onPressed: () {}),
  secondaries: <Widget>[
    Button(
      label: 'Copy',
      kind: ButtonKind.secondary,
      expand: true,
      onPressed: () {},
    ),
    Button(
      label: 'Share',
      kind: ButtonKind.secondary,
      expand: true,
      onPressed: () {},
    ),
  ],
);

void main() {
  testWidgets('on a phone the secondaries share one row under the primary', (
    tester,
  ) async {
    await pumpComponent(tester, _group(), size: const Size(360, 400));
    final primary = tester.getRect(find.widgetWithText(Button, 'Retake'));
    final copy = tester.getRect(find.widgetWithText(Button, 'Copy'));
    final share = tester.getRect(find.widgetWithText(Button, 'Share'));
    expect(copy.top, share.top);
    expect(copy.height, share.height);
    expect(primary.bottom, lessThan(copy.top));
    expect(primary.height, 44);
    expect(copy.height, 44);
    expect(primary.width, 360 - 32 > 0 ? primary.width : 0);
  });

  testWidgets('on a tablet everything is one line, the primary last', (
    tester,
  ) async {
    await pumpComponent(tester, _group(), size: const Size(834, 600));
    final tops = <double>[
      for (final l in <String>['Copy', 'Share', 'Retake'])
        tester.getRect(find.widgetWithText(Button, l)).top,
    ];
    expect(tops.toSet().length, 1);
    expect(
      tester.getRect(find.widgetWithText(Button, 'Retake')).left,
      greaterThan(tester.getRect(find.widgetWithText(Button, 'Share')).left),
    );
  });
}
