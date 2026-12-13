import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  const inset = 120.0;

  Widget shell([ScrollController? controller]) => AppRefreshScrollView(
    controller: controller,
    padding: const EdgeInsets.only(top: inset),
    screenInsets: false,
    onRefresh: () async {},
    slivers: [
      SliverList.list(
        children: [
          for (var i = 0; i < 30; i++)
            SizedBox(height: 100, child: Text('row $i')),
        ],
      ),
    ],
  );

  testWidgets('the top inset scrolls away with the content', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpComponent(tester, shell(controller));
    expect(tester.getTopLeft(find.text('row 0')).dy, inset);

    controller.jumpTo(400);
    await tester.pump();

    // 400 scrolled: the 120 inset and rows 0 to 2 are gone, row 3 is 20 in.
    expect(tester.getTopLeft(find.text('row 3')).dy, 20);
  });

  testWidgets('the pull spinner shows below the top inset', (tester) async {
    await pumpComponent(tester, shell());

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('row 0')),
    );
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump();

    final rows = tester.getTopLeft(find.text('row 0')).dy;
    final spinner = tester.getRect(
      find.byKey(const ValueKey('app-refresh-spinner')),
    );
    expect(spinner.top, greaterThanOrEqualTo(inset));
    expect(spinner.bottom, lessThanOrEqualTo(rows));
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
