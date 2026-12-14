import 'package:apparule/src/core/ui/sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';
import '../../adaptive/adaptive_helpers.dart';

const Size _phone = Size(390, 844);
const Size _ipad = Size(820, 1180);

/// A sheet form: a field and a Save that closes with what was typed.
class _Form extends StatefulWidget {
  const _Form({this.loaded});

  /// Text the form fills in by itself after it opens.
  final String? loaded;

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  final TextEditingController _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    // An edit form fills after its load, once the sheet is on screen.
    final loaded = widget.loaded;
    if (loaded != null) {
      Future<void>.delayed(
        const Duration(milliseconds: 500),
        () => mounted ? _text.text = loaded : null,
      );
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      TextField(key: const Key('field'), controller: _text),
      TextButton(
        onPressed: () => Navigator.of(context).pop(_text.text),
        child: const Text('Save'),
      ),
    ],
  );
}

Future<void> _open(
  WidgetTester tester,
  Future<Object?> Function(BuildContext context) open,
) async {
  await tester.pumpApp(
    Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => open(context),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Future<Object?> _form(BuildContext context) =>
    Sheet.show<String>(context, title: 'Add Note', child: const _Form());

Future<void> _type(WidgetTester tester, String text) async {
  await tester.tap(find.byKey(const Key('field')));
  await tester.pump();
  await tester.enterText(find.byKey(const Key('field')), text);
  await tester.pump();
}

/// A tap on the scrim, well above any sheet.
Future<void> _tapScrim(WidgetTester tester) async {
  await tester.tapAt(const Offset(40, 60));
  await tester.pumpAndSettle();
}

void main() {
  group('Sheet', () {
    testWidgets('Sheet.show presents and Close dismisses', (tester) async {
      useWindow(tester, _phone);
      await _open(
        tester,
        (context) => Sheet.show<void>(
          context,
          title: 'Report Post',
          child: const Text('Body'),
        ),
      );
      expect(find.byType(Sheet), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(Sheet), findsNothing);
    });

    for (final (name, size) in <(String, Size)>[
      ('phone', _phone),
      ('iPad', _ipad),
    ]) {
      testWidgets('a tap on the scrim closes the sheet ($name)', (
        tester,
      ) async {
        useWindow(tester, size);
        await _open(
          tester,
          (context) => Sheet.show<void>(
            context,
            title: 'Report Post',
            child: const Text('Body'),
          ),
        );
        expect(find.byType(Sheet), findsOneWidget);

        await tester.tap(find.text('Body'));
        await tester.pumpAndSettle();
        expect(find.byType(Sheet), findsOneWidget, reason: 'inside stays');

        await _tapScrim(tester);
        expect(find.byType(Sheet), findsNothing);
      });
    }

    testWidgets('a body that fills the route still closes on a tap outside', (
      tester,
    ) async {
      useWindow(tester, _phone);
      await _open(
        tester,
        (context) => Sheet.showBuilt<void>(
          context,
          (_) => const Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: 300,
              width: double.infinity,
              child: ColoredBox(color: Colors.white, child: Text('Panel')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Panel'));
      await tester.pumpAndSettle();
      expect(find.text('Panel'), findsOneWidget);

      await _tapScrim(tester);
      expect(find.text('Panel'), findsNothing);
    });

    testWidgets('a swipe down still closes the sheet', (tester) async {
      useWindow(tester, _phone);
      await _open(
        tester,
        (context) => Sheet.show<void>(
          context,
          title: 'Report Post',
          child: const Text('Body'),
        ),
      );
      await tester.fling(find.text('Report Post'), const Offset(0, 400), 1500);
      await tester.pumpAndSettle();
      expect(find.byType(Sheet), findsNothing);
    });

    group('typed text', () {
      for (final (name, size) in <(String, Size)>[
        ('phone', _phone),
        ('iPad', _ipad),
      ]) {
        testWidgets('a tap outside asks before it drops it ($name)', (
          tester,
        ) async {
          useWindow(tester, size);
          await _open(tester, _form);
          await _type(tester, 'Hem by 2 cm');

          await _tapScrim(tester);
          expect(find.text('Discard what you typed?'), findsOneWidget);

          await tester.tap(find.text('Keep Editing'));
          await tester.pumpAndSettle();
          expect(find.text('Add Note'), findsOneWidget);
          expect(find.text('Hem by 2 cm'), findsOneWidget);

          await _tapScrim(tester);
          await tester.tap(find.text('Discard'));
          await tester.pumpAndSettle();
          expect(find.text('Add Note'), findsNothing);
        });
      }

      testWidgets('a swipe down asks too, and Keep Editing keeps the text', (
        tester,
      ) async {
        useWindow(tester, _phone);
        await _open(tester, _form);
        await _type(tester, 'Hem by 2 cm');

        await tester.fling(find.text('Add Note'), const Offset(0, 400), 1500);
        await tester.pumpAndSettle();
        expect(find.text('Discard what you typed?'), findsOneWidget);

        await tester.tap(find.text('Keep Editing'));
        await tester.pumpAndSettle();
        expect(find.text('Add Note'), findsOneWidget);
        expect(find.text('Hem by 2 cm'), findsOneWidget);
        expect(
          tester.getRect(find.text('Add Note')).top,
          lessThan(_phone.height - 100),
          reason: 'the sheet rose back',
        );
      });

      testWidgets('the Close button asks too', (tester) async {
        useWindow(tester, _phone);
        await _open(tester, _form);
        await _type(tester, 'Hem by 2 cm');

        await tester.tap(find.bySemanticsLabel('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Discard what you typed?'), findsOneWidget);
      });

      testWidgets('an untouched or cleared field closes without asking', (
        tester,
      ) async {
        useWindow(tester, _phone);
        await _open(tester, _form);
        await _type(tester, 'x');
        await _type(tester, '');

        await _tapScrim(tester);
        expect(find.text('Discard what you typed?'), findsNothing);
        expect(find.text('Add Note'), findsNothing);
      });

      testWidgets('text a form fills in by itself is no draft', (tester) async {
        useWindow(tester, _phone);
        await _open(
          tester,
          (context) => Sheet.show<String>(
            context,
            title: 'Add Note',
            child: const _Form(loaded: 'Saved note'),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Saved note'), findsOneWidget);

        await _tapScrim(tester);
        expect(find.text('Discard what you typed?'), findsNothing);
        expect(find.text('Add Note'), findsNothing);
      });

      testWidgets("the form's own Save never asks", (tester) async {
        useWindow(tester, _phone);
        Object? saved;
        await _open(tester, (context) async => saved = await _form(context));
        await _type(tester, 'Hem by 2 cm');

        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(find.text('Discard what you typed?'), findsNothing);
        expect(find.text('Add Note'), findsNothing);
        expect(saved, 'Hem by 2 cm');
      });
    });
  });
}
