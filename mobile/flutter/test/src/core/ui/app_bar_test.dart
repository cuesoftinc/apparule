import 'package:apparule/src/core/ui/app_bar.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/brand_wordmark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('AppTopBar', () {
    testWidgets('root paints the wordmark with no back control', (
      tester,
    ) async {
      await tester.pumpApp(
        const Scaffold(appBar: AppTopBar(title: 'Apparule')),
      );

      final wordmark = tester.widget<BrandWordmark>(find.byType(BrandWordmark));
      expect(wordmark.semanticsLabel, 'Apparule');
      expect(find.bySemanticsLabel('Back'), findsNothing);
    });

    testWidgets('sub kind shows the named back control and fires onBack', (
      tester,
    ) async {
      var backs = 0;
      await tester.pumpApp(
        Scaffold(
          appBar: AppTopBar(
            kind: AppTopBarKind.sub,
            title: 'Order #A2041',
            onBack: () => backs++,
          ),
        ),
      );

      await tester.tap(find.bySemanticsLabel('Back'));
      await tester.pump();

      expect(backs, 1);
      expect(find.text('Order #A2041'), findsOneWidget);
    });

  });
}
