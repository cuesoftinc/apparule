import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/theme/tokens/type_tokens.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// The 64 px icon disc and the 44 px button of a `StateMessage`.
const double _disc = 64;
const double _button = 44;

/// The height a `StateMessage` takes: 32 px above and below, the disc,
/// [titleLines] Heading lines, [bodyLines] Body lines and a button when
/// [action], 12 px between the parts, all from the type and space tokens.
double stateMessageHeight({
  required int bodyLines,
  int titleLines = 1,
  bool action = true,
}) {
  final heading =
      AppTypeTokens.heading.fontSize! * AppTypeTokens.heading.height!;
  final bodyLine = AppTypeTokens.body.fontSize! * AppTypeTokens.body.height!;
  return 2 * AppSpaceTokens.s32 +
      _disc +
      AppSpaceTokens.s12 +
      titleLines * heading +
      (bodyLines > 0 ? AppSpaceTokens.s12 + bodyLines * bodyLine : 0) +
      (action ? AppSpaceTokens.s12 + _button : 0);
}

/// The height the `StateMessage` on screen must take for the copy it shows:
/// its title and body lines are read off the drawn text, so wrapping does
/// not need to be known, and the rest is [stateMessageHeight].
double stateMessageHeightFor(WidgetTester tester) {
  final state = find.byType(StateMessage);
  final widget = tester.widget<StateMessage>(state);
  int lines(String text, TextStyle style) =>
      (tester
                  .getSize(
                    find.descendant(of: state, matching: find.text(text)),
                  )
                  .height /
              (style.fontSize! * style.height!))
          .round();
  final body = widget.body;
  return stateMessageHeight(
    titleLines: lines(widget.title, AppTypeTokens.heading),
    bodyLines: body == null ? 0 : lines(body, AppTypeTokens.body),
    action: widget.actionLabel != null && widget.onAction != null,
  );
}
