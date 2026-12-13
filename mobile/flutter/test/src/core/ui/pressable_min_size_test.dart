import 'package:apparule/src/core/ui/pressable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget link({double minSize = 0, VoidCallback? onPressed}) => Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: AppPressable(
        minSize: minSize,
        onPressed: onPressed,
        builder: (context, state) => const Text('Link'),
      ),
    ),
  );

  testWidgets('minSize grows the tap area to 44 and keeps the text size', (
    tester,
  ) async {
    await tester.pumpWidget(link(minSize: 44, onPressed: () {}));
    final area = tester.getSize(find.byType(AppPressable));
    expect(area.height, 44);
    expect(area.width, greaterThanOrEqualTo(44));
    final text = tester.getSize(find.text('Link'));
    expect(text.height, lessThan(44));
  });

  testWidgets('a tap 15 dp under the text still lands', (tester) async {
    var taps = 0;
    await tester.pumpWidget(link(minSize: 44, onPressed: () => taps++));
    final text = tester.getRect(find.text('Link'));
    await tester.tapAt(text.center + const Offset(0, 15));
    expect(taps, 1);
  });

  testWidgets('without minSize the drawing keeps its own size', (tester) async {
    await tester.pumpWidget(link(onPressed: () {}));
    expect(
      tester.getSize(find.byType(AppPressable)),
      tester.getSize(find.text('Link')),
    );
  });
}
