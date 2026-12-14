import 'dart:async';

import 'package:apparule/src/features/measurements/presentation/capture_launcher.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// Take Measurements right after sign-in: the account read can fail while the
/// session settles, and the tap must read again or say so, never do nothing.
void main() {
  Future<int> tapWithReads(WidgetTester tester, {required int failures}) async {
    var reads = 0;
    await tester.pumpApp(
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => unawaited(launchCaptureFlow(context)),
            child: const Text('go'),
          ),
        ),
      ),
      overrides: [
        manualTemplateProvider.overrideWith((ref) async {
          reads++;
          if (reads <= failures) throw StateError('session settling');
          return MeasurementTemplate.values.first;
        }),
      ],
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    return reads;
  }

  testWidgets('a failed first read is read again', (tester) async {
    expect(await tapWithReads(tester, failures: 1), 2);
    expect(find.text('Something went wrong — try again.'), findsNothing);
  });

  testWidgets('a read that keeps failing says so', (tester) async {
    expect(await tapWithReads(tester, failures: 9), 3);
    expect(find.text('Something went wrong — try again.'), findsOneWidget);
  });
}
