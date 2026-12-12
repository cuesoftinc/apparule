import 'dart:math' as math;

import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/action_group.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// FloatingActionBar — the one bar of a screen's primary actions (Try On,
/// Order, Save, Continue): the existing [Button]s on a [FloatingGlass] that
/// floats over the bottom edge, never pinned under the content. Place it as
/// the `bar` of a `FloatingBarHost` (`AppScreen` does this for its `actions`)
/// so the body runs under it and its last row clears it.
///
/// [FloatingActionBar.new] takes the actions in reading order, stacked;
/// [FloatingActionBar.group] lays them out by the [ActionGroup] rules (the
/// filled primary, the outline secondaries side by side under it; one line
/// at the end on a tablet window). Every button in the bar is a 48 dp target.
class FloatingActionBar extends StatelessWidget {
  const FloatingActionBar({required List<Widget> this.actions, super.key})
    : primary = null,
      secondaries = const <Button>[];

  const FloatingActionBar.group({
    required Widget this.primary,
    this.secondaries = const <Button>[],
    super.key,
  }) : actions = null;

  final List<Widget>? actions;
  final Widget? primary;
  final List<Button> secondaries;

  @override
  Widget build(BuildContext context) {
    final content = actions != null
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpaceTokens.s8,
            children: actions!,
          )
        : ActionGroup(primary: primary!, secondaries: secondaries);
    return FloatingGlass(
      radius: BorderRadius.circular(context.appRadii.xxl),
      child: Padding(
        // The pill is 4 px wider than the button each side, so the button
        // is the page's 362 px between its 20 px margins.
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s4,
          vertical: AppLayoutTokens.barInset,
        ),
        child: ButtonTouchTarget(child: content),
      ),
    );
  }
}

/// KeyboardFit — the body of a `FloatingBarHost` with the keyboard up: it
/// ends at the keyboard so a focused field stays in view, and the floating
/// bar rides on the keyboard. Use it for a body with text fields.
class KeyboardFit extends StatelessWidget {
  const KeyboardFit({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: MediaQuery(
        data: media.copyWith(
          viewInsets: media.viewInsets.copyWith(bottom: 0),
          padding: media.padding.copyWith(
            bottom: math.max(0, media.padding.bottom - keyboard),
          ),
        ),
        child: child,
      ),
    );
  }
}
