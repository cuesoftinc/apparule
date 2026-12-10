import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/presentation/press_kit_screen.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_settings_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

T _read<T>(WidgetTester tester, Provider<T> provider) =>
    ProviderScope.containerOf(
      tester.element(find.byType(SizedBox).first),
    ).read(provider);

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(393, 1200)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('a designer prices a look for buyers and takes the price off', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpApp(const WholesaleSettingsScreen());
    await tester.pumpAndSettle();
    final repo = _read(tester, wholesaleRepositoryProvider);
    expect(find.text('Ivory mermaid gown'), findsOneWidget);

    await tester.tap(find.text('Ivory mermaid gown'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).at(3), '125');
    await tester.enterText(find.byType(EditableText).at(4), 'gbp');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    final saved = (await repo.myLooks()).single;
    expect(saved.priceMinor, 12500);
    expect(saved.currency, 'GBP');

    await tester.tap(find.text('Ivory mermaid gown'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove Price'));
    await tester.pumpAndSettle();
    expect((await repo.myLooks()).single.priceMinor, isNull);
  });

  testWidgets('a price without a currency code is refused', (tester) async {
    _phone(tester);
    await tester.pumpApp(const WholesaleSettingsScreen());
    await tester.pumpAndSettle();
    final repo = _read(tester, wholesaleRepositoryProvider);
    await tester.tap(find.text('Ivory mermaid gown'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).at(3), '125');
    await tester.enterText(find.byType(EditableText).at(4), 'G');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect((await repo.myLooks()).single.priceMinor, isNull);
  });

  testWidgets('a designer adds a picture to the press kit', (tester) async {
    _phone(tester);
    await tester.pumpApp(const SizedBox());
    final repo = _read(tester, pressRepositoryProvider);
    await repo.saveDesignerKit(
      const PressKitDraft(bio: 'Bio', published: true),
    );
    await tester.pumpApp(const PressKitScreen.designer(username: 'me'));
    await tester.pumpAndSettle();
    expect(find.text('Add Image'), findsOneWidget);
    await tester.ensureVisible(find.text('Add Image'));
    await tester.tap(find.text('Add Image'));
    await tester.pumpAndSettle();
    final kit = await repo.designerKit('me');
    expect(kit.images, hasLength(1));
  });
}
