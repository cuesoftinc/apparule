import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:material_ui/material_ui.dart';

/// ActionGroup — the one way a screen lays out several actions: the filled
/// [primary] on top, the outline [secondaries] side by side in one row under
/// it. On a tablet window everything sits on one line at the end, the primary
/// last. Buttons are `expand: true` parts of the standard height.
class ActionGroup extends StatelessWidget {
  const ActionGroup({
    required this.primary,
    this.secondaries = const <Button>[],
    this.maxWidth = 280,
    super.key,
  });

  final Widget primary;
  final List<Button> secondaries;

  /// The widest a button grows on a tablet window.
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (!context.windowClass.isCompact) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          for (final button in <Widget>[...secondaries, primary])
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: button,
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        primary,
        if (secondaries.isNotEmpty)
          Row(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              // Width follows the label, so a long label never truncates.
              for (final button in secondaries)
                Expanded(flex: button.label.length + 6, child: button),
            ],
          ),
      ],
    );
  }
}
