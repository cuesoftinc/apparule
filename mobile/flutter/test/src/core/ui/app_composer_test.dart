import 'dart:typed_data';

import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:apparule/src/core/ui/ui_kit.dart' show AppPhoto;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    group('AppComposer (${platform.name})', () {
      late TextEditingController controller;
      late List<String> sent;

      setUp(() {
        controller = TextEditingController();
        sent = <String>[];
      });
      tearDown(() => controller.dispose());

      Future<void> pump(
        WidgetTester tester, {
        AppComposerVariant variant = AppComposerVariant.surface,
        AppComposerState state = AppComposerState.empty,
        bool hasAttachment = false,
        String? disabledHint,
        String? sentLabel,
        List<Widget> leading = const <Widget>[],
        List<Widget> trailing = const <Widget>[],
        List<Widget> outside = const <Widget>[],
        String? sendText,
        Brightness brightness = Brightness.light,
      }) => pumpComponent(
        tester,
        SizedBox(
          width: 361,
          child: AppComposer(
            controller: controller,
            onSend: sent.add,
            hint: 'Message',
            disabledHint: disabledHint,
            sentLabel: sentLabel,
            sendLabel: 'Send message',
            variant: variant,
            state: state,
            hasAttachment: hasAttachment,
            leading: leading,
            trailing: trailing,
            outside: outside,
            sendText: sendText,
          ),
        ),
        brightness: brightness,
        platform: platform,
      );

      testWidgets('the surface variant draws the hint on a flat docked pill', (
        tester,
      ) async {
        await pump(tester);
        expect(find.text('Message'), findsOneWidget);
        expect(find.byType(FloatingGlass), findsNothing);
        expect(
          tester.getSize(find.byType(AppComposer)).height,
          AppLayoutTokens.composerHeight,
        );
      });

      testWidgets('Send shows only with text or an attachment', (
        tester,
      ) async {
        await pump(tester);
        expect(find.bySemanticsLabel('Send message'), findsNothing);
        await tester.enterText(find.byType(TextField), '   ');
        await tester.pump();
        expect(find.bySemanticsLabel('Send message'), findsNothing);
        await tester.enterText(find.byType(TextField), ' Hi there ');
        await tester.pump();
        expect(find.bySemanticsLabel('Send message'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Send message'));
        expect(sent, <String>['Hi there']);

        controller.clear();
        await pump(tester, hasAttachment: true);
        expect(find.bySemanticsLabel('Send message'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Send message'));
        expect(sent, <String>['Hi there', '']);
      });

      testWidgets('the keyboard send key sends text and ignores an empty one', (
        tester,
      ) async {
        await pump(tester);
        await tester.showKeyboard(find.byType(TextField));
        await tester.testTextInput.receiveAction(TextInputAction.send);
        expect(sent, isEmpty);
        await tester.enterText(find.byType(TextField), 'Love it');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        expect(sent, <String>['Love it']);
      });

      testWidgets('Disabled shows the disabled hint and takes no input', (
        tester,
      ) async {
        controller.text = 'draft';
        await pump(
          tester,
          state: AppComposerState.disabled,
          disabledHint: 'You can’t message this account',
          leading: <Widget>[
            AppComposerAction(
              icon: AppIcons.camera,
              label: 'Camera',
              onPressed: () => sent.add('camera'),
            ),
          ],
        );
        expect(find.text('You can’t message this account'), findsOneWidget);
        expect(find.text('Message'), findsNothing);
        expect(
          tester.widget<TextField>(find.byType(TextField)).enabled,
          isFalse,
        );
        await tester.tap(find.bySemanticsLabel('Camera'), warnIfMissed: false);
        expect(sent, isEmpty);
        expect(find.bySemanticsLabel('Send message'), findsNothing);
      });

      testWidgets('Sending shows the spinner and blocks a second send', (
        tester,
      ) async {
        controller.text = 'On its way';
        await pump(tester, state: AppComposerState.sending);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        await tester.tap(
          find.bySemanticsLabel('Send message'),
          warnIfMissed: false,
        );
        await tester.showKeyboard(find.byType(TextField));
        await tester.testTextInput.receiveAction(TextInputAction.send);
        expect(sent, isEmpty);
      });

      testWidgets('Sent shows its label in place of the field', (tester) async {
        await pump(
          tester,
          variant: AppComposerVariant.onMedia,
          state: AppComposerState.sent,
          sentLabel: 'Sent',
        );
        expect(find.text('Sent'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
      });

      testWidgets('the pill grows with the text to the max lines, no more', (
        tester,
      ) async {
        await pump(tester);
        final one = tester.getSize(find.byType(AppComposer)).height;
        String lines(int n) => List<String>.filled(n, 'line').join('\n');
        await tester.enterText(find.byType(TextField), lines(3));
        await tester.pump();
        final three = tester.getSize(find.byType(AppComposer)).height;
        await tester.enterText(
          find.byType(TextField),
          lines(AppLayoutTokens.composerMaxLines),
        );
        await tester.pump();
        final max = tester.getSize(find.byType(AppComposer)).height;
        await tester.enterText(
          find.byType(TextField),
          lines(AppLayoutTokens.composerMaxLines + 6),
        );
        await tester.pump();
        final over = tester.getSize(find.byType(AppComposer)).height;
        expect(one, AppLayoutTokens.composerHeight);
        expect(three, greaterThan(one));
        expect(max, greaterThan(three));
        expect(over, max);
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.maxLines, AppLayoutTokens.composerMaxLines);
      });

      testWidgets('the media variant draws dark glass with light text', (
        tester,
      ) async {
        await pump(
          tester,
          variant: AppComposerVariant.onMedia,
          brightness: Brightness.dark,
        );
        final colors = colorsOf(Brightness.dark);
        expect(
          tester.widget<FloatingGlass>(find.byType(FloatingGlass)).media,
          isTrue,
        );
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.style!.color, colors.textOnMedia);
        expect(field.decoration!.hintStyle!.color, colors.textOnMediaSoft);
        expect(field.cursorColor, colors.textOnMedia);
        await tester.enterText(find.byType(TextField), 'Hi');
        await tester.pump();
        expect(
          find.descendant(
            of: find.byType(AppComposer),
            matching: fillOf(colors.accentDefault),
          ),
          findsOneWidget,
        );
      });

      testWidgets('every control is a 48 dp touch target', (tester) async {
        await pump(
          tester,
          leading: <Widget>[
            AppComposerAction(
              icon: AppIcons.image,
              label: 'Library',
              onPressed: () {},
            ),
          ],
          trailing: <Widget>[
            AppComposerAction(
              icon: AppIcons.heart,
              label: 'Heart',
              onPressed: () {},
            ),
          ],
        );
        await tester.enterText(find.byType(TextField), 'Hi');
        await tester.pump();
        for (final label in <String>['Library', 'Heart', 'Send message']) {
          final size = tester.getSize(find.bySemanticsLabel(label));
          expect(
            size.width,
            greaterThanOrEqualTo(AppLayoutTokens.touchTarget),
            reason: label,
          );
          expect(
            size.height,
            greaterThanOrEqualTo(AppLayoutTokens.touchTarget),
            reason: label,
          );
        }
      });

      testWidgets('the comment variant carries the viewer avatar', (
        tester,
      ) async {
        await pump(tester, outside: const <Widget>[AppComposerAvatar()]);
        expect(find.byIcon(AppIcons.user), findsOneWidget);
        final avatar = tester.getRect(find.byType(AppComposerAvatar));
        final pill = tester.getRect(
          fillOf(colorsOf(Brightness.light).bgGround).first,
        );
        expect(avatar.size, const Size.square(40));
        expect(avatar.right, lessThan(pill.left));
      });

      testWidgets('the pill is the field grey, the camera a solid disc', (
        tester,
      ) async {
        await pump(
          tester,
          leading: <Widget>[
            AppComposerAction(
              icon: AppIcons.camera,
              label: 'Camera',
              style: AppComposerActionStyle.disc,
              onPressed: () {},
            ),
          ],
        );
        final colors = colorsOf(Brightness.light);
        expect(fillOf(colors.bgGround), findsWidgets);
        final disc = find.descendant(
          of: find.byType(AppComposer),
          matching: fillOf(colors.accentDefault),
        );
        expect(tester.getSize(disc), const Size.square(AppComposer.discSize));
      });

      testWidgets('a comment sends with the word, not the arrow', (
        tester,
      ) async {
        await pump(tester, sendText: 'Post');
        expect(find.text('Post'), findsNothing);
        await tester.enterText(find.byType(TextField), 'Lovely');
        await tester.pump();
        expect(find.text('Post'), findsOneWidget);
        expect(find.byIcon(AppIcons.arrowUp), findsNothing);
        await tester.tap(find.text('Post'));
        expect(sent, <String>['Lovely']);
      });

      testWidgets('focus draws a ring around the pill', (tester) async {
        await pump(tester);
        final ring = colorsOf(Brightness.light).focusRing;
        expect(focusRingOf(ring), findsNothing);
        await tester.tap(find.byType(TextField));
        await tester.pump();
        expect(focusRingOf(ring), findsOneWidget);
      });
    });
  }

  testWidgets('the reply chip names the target and cancels', (tester) async {
    var cancelled = 0;
    await pumpComponent(
      tester,
      SizedBox(
        width: 361,
        child: AppComposerReplyChip(
          label: 'Replying to ada',
          cancelLabel: 'Cancel reply',
          onCancel: () => cancelled++,
        ),
      ),
    );
    expect(find.text('Replying to ada'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Cancel reply'));
    expect(cancelled, 1);
  });

  testWidgets('the reply chip shows the quoted line under the target', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      SizedBox(
        width: 361,
        child: AppComposerReplyChip(
          label: 'Replying to ada',
          detail: 'Can you do it in ivory?',
          cancelLabel: 'Cancel reply',
          onCancel: () {},
        ),
      ),
    );
    final label = tester.getTopLeft(find.text('Replying to ada'));
    final detail = tester.getTopLeft(find.text('Can you do it in ivory?'));
    expect(detail.dy, greaterThan(label.dy));
    expect(detail.dx, label.dx);
    expect(find.byType(FloatingGlass), findsNothing);
  });

  testWidgets('a strip is a flat card with the large radius', (tester) async {
    await pumpComponent(
      tester,
      const SizedBox(
        width: 361,
        child: AppComposerStrip(child: SizedBox(height: 40)),
      ),
    );
    expect(find.byType(FloatingGlass), findsNothing);
    final card = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(AppComposerStrip),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final radius = (card.decoration as BoxDecoration).borderRadius;
    expect(radius, isNotNull);
    expect(radius, isNot(BorderRadius.circular(1000)));
    expect(
      tester.getSize(find.byType(AppComposerStrip)).width,
      361,
    );
  });

  testWidgets('photos waiting: one thumb each, remove is a 44 target', (
    tester,
  ) async {
    final removed = <int>[];
    await pumpComponent(
      tester,
      SizedBox(
        width: 361,
        child: AppComposerPhotos(
          images: List<ImageProvider<Object>>.filled(
            3,
            MemoryImage(Uint8List(0)),
          ),
          removeLabel: 'Remove Photo',
          onRemove: removed.add,
        ),
      ),
    );
    expect(find.byType(AppPhoto), findsNWidgets(3));
    expect(find.byType(FloatingGlass), findsNothing);
    final target = tester.getSize(find.bySemanticsLabel('Remove Photo').first);
    expect(target.width, greaterThanOrEqualTo(44));
    expect(target.height, greaterThanOrEqualTo(44));
    await tester.tap(find.bySemanticsLabel('Remove Photo').at(1));
    expect(removed, <int>[1]);
  });

  testWidgets('the reactions sit flat and report the tapped emoji', (
    tester,
  ) async {
    final reacted = <String>[];
    await pumpComponent(
      tester,
      AppComposerReactions(
        reactions: const <String>['A', 'B', 'C'],
        onReact: reacted.add,
      ),
    );
    expect(find.byType(FloatingGlass), findsNothing);
    await tester.tap(find.text('B'));
    expect(reacted, <String>['B']);
  });
}
