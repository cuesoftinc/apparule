import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ads_screens_test.dart' show open, scrollSettingsToEnd;

void main() {
  testWidgets('a designer reaches the Ads Manager from Settings', (
    tester,
  ) async {
    await open(tester, '/settings');
    await scrollSettingsToEnd(tester);
    expect(find.text('Ads'), findsOneWidget);
    await tester.tap(find.text('Ads'));
    await tester.pumpAndSettle();
    expect(find.text('Your Campaigns'), findsOneWidget);
  });

  testWidgets('a shopper sees no Ads row in Settings', (tester) async {
    await open(tester, '/settings', persona: ViewerPersona.shopper);
    await scrollSettingsToEnd(tester);
    expect(find.text('Ads'), findsNothing);
  });
}
