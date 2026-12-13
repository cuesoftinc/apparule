import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/presentation/press_kit_screen.dart';
import 'package:apparule/src/features/press/presentation/press_providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/no_share_sheet.dart';
import '../../../helpers/pump_app.dart';

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(393, 1400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

PressRepository _repo(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(PressKitScreen)),
).read(pressRepositoryProvider);

Future<void> _reader(
  WidgetTester tester, {
  required ViewerPersona persona,
  List<Uri>? opened,
}) async {
  _phone(tester);
  await tester.pumpApp(
    const PressKitScreen.designer(username: 'adaora.studio'),
    viewerPersona: persona,
    overrides: <Override>[
      kitFileOpenerProvider.overrideWithValue((url) async {
        opened?.add(url);
        return true;
      }),
    ],
  );
  await tester.pumpAndSettle();
}

void main() {
  useNoShareSheet();

  testWidgets('verified press see the lookbook and a Download on every file', (
    tester,
  ) async {
    await _reader(tester, persona: ViewerPersona.press);
    expect(find.text('Lookbook'), findsOneWidget);
    expect(find.text('Approved Images'), findsOneWidget);
    // Two photos and one lookbook page.
    expect(find.widgetWithText(Button, 'Download'), findsNWidgets(3));
    expect(find.widgetWithText(Button, 'Download All'), findsOneWidget);
    expect(
      find.text('Downloads open once staff verify your press account'),
      findsNothing,
    );
  });

  testWidgets('Download opens that file at its signed link', (tester) async {
    final opened = <Uri>[];
    await _reader(tester, persona: ViewerPersona.press, opened: opened);
    await tester.tap(find.widgetWithText(Button, 'Download').first);
    await tester.pumpAndSettle();
    expect(
      opened.single.toString(),
      'https://files.example/kit-adaora/photo-0.jpg',
    );
  });

  testWidgets('Download All hands over every link, photos then lookbook', (
    tester,
  ) async {
    String? copied;
    await _reader(tester, persona: ViewerPersona.press);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<Object?, Object?>;
            copied = '${args['text']}';
          }
          return null;
        });
    await tester.tap(find.widgetWithText(Button, 'Download All'));
    await tester.pumpAndSettle();
    expect(
      copied,
      'photo-01.jpg https://files.example/kit-adaora/photo-0.jpg\n'
      'photo-02.jpg https://files.example/kit-adaora/photo-1.jpg\n'
      'lookbook-01.jpg https://files.example/kit-adaora/lookbook-0.jpg',
    );
    expect(find.text('Download links copied'), findsOneWidget);
  });

  testWidgets('an unverified reader sees no Download, only why', (
    tester,
  ) async {
    await _reader(tester, persona: ViewerPersona.shopper);
    expect(find.widgetWithText(Button, 'Download'), findsNothing);
    expect(find.widgetWithText(Button, 'Download All'), findsNothing);
    expect(
      find.text('Downloads open once staff verify your press account'),
      findsOneWidget,
    );
    expect(find.text('Lookbook'), findsOneWidget);
  });

  testWidgets('the refused download says so and opens nothing', (tester) async {
    final opened = <Uri>[];
    await _reader(tester, persona: ViewerPersona.press, opened: opened);
    // The press role is turned off after the page drew.
    await _repo(tester).leave();
    await tester.tap(find.widgetWithText(Button, 'Download').first);
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.text('Couldn’t get the download — try again.'), findsOneWidget);
  });

  testWidgets('an owner adds a lookbook page apart from the photos', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpApp(const SizedBox());
    final repo = ProviderScope.containerOf(
      tester.element(find.byType(SizedBox).first),
    ).read(pressRepositoryProvider);
    await repo.saveDesignerKit(
      const PressKitDraft(bio: 'Bio', published: true),
    );
    await tester.pumpApp(const PressKitScreen.designer(username: 'me'));
    await tester.pumpAndSettle();
    expect(find.text('Add Lookbook Page'), findsOneWidget);
    await tester.ensureVisible(find.text('Add Lookbook Page'));
    await tester.tap(find.text('Add Lookbook Page'));
    await tester.pumpAndSettle();
    final kit = await repo.designerKit('me');
    expect(kit.lookbook, hasLength(1));
    expect(kit.images, isEmpty);
  });
}
