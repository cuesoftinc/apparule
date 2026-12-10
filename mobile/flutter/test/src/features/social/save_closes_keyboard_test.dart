import 'dart:ui' show Size;

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/boot_app.dart';
import '../../../helpers/in_memory_persistence.dart';

void main() {
  for (final (persona, route, save) in <(ViewerPersona, String, String)>[
    (ViewerPersona.press, '/press', 'Save'),
    (ViewerPersona.buyer, '/buyer', 'Save'),
    (ViewerPersona.model, '/models/edit', 'Save'),
    (ViewerPersona.buyer, '/wholesale/settings', 'Save'),
  ]) {
    testWidgets('Save on $route puts the keyboard away', (tester) async {
      tester.view
        ..physicalSize = const Size(412, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        viewerPersona: persona,
        persistenceService: InMemoryPersistenceService()
          ..sessionToken = AuthRepositoryFake.fakeSessionToken,
      );
      routerOf(tester).go(route);
      await tester.pumpAndSettle();
      final field = find.byType(EditableText).first;
      await tester.enterText(field, '12');
      await tester.pump();
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);

      final button = find.bySemanticsLabel(save);
      await tester.ensureVisible(button.last);
      await tester.tap(button.last);
      await tester.pumpAndSettle();

      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isFalse);
    });
  }
}
