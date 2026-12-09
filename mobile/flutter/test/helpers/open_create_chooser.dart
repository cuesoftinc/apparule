import 'dart:async';

import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/features/measurements/presentation/create_chooser.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens the measurement chooser sheet from the shell. The plus left the tab
/// bar (the bar is Home, Reels, Messages, Discover, You), so tests that
/// cover the chooser and the capture routing open it directly.
Future<void> openCreateChooser(WidgetTester tester) async {
  unawaited(showCreateChooser(tester.element(find.byType(AppShell))));
  await tester.pumpAndSettle();
}
