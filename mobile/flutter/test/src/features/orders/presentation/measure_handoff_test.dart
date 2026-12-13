import 'package:apparule/src/features/orders/presentation/measure_handoff.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('an order with no measurements asks for the /measure route', (
    tester,
  ) async {
    final asked = <String>[];
    final router = GoRouter(
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (context, _) => TextButton(
            onPressed: () => openMeasure(context),
            child: const Text('measure'),
          ),
        ),
        GoRoute(
          path: '/measure',
          builder: (context, state) {
            asked.add(state.uri.path);
            return const Text('measure tab');
          },
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('measure'));
    await tester.pumpAndSettle();
    expect(asked, <String>['/measure']);
    expect(measureRoutePath, '/measure');
  });
}
