import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

/// A section head that follows another section has the 32 section gap above
/// it and 8 below; a first head keeps its 48 row.
void main() {
  testWidgets('a spaced section head has the 32 section gap above it', (
    tester,
  ) async {
    await tester.pumpApp(
      const Column(
        children: <Widget>[
          AppSectionHead('First'),
          AppSectionHead('Second', spaced: true),
        ],
      ),
    );

    final first = tester.getRect(find.byType(AppSectionHead).first);
    final second = tester.getRect(find.byType(AppSectionHead).last);
    expect(first.height, 48);
    final text = tester.getRect(find.text('Second'));
    expect(text.top - second.top, 32);
    expect(second.bottom - text.bottom, 8);
  });
}
