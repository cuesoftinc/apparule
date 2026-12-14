import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:material_ui/material_ui.dart';

/// One round icon action of an IconActionRow; a `null` `onPressed` draws it
/// disabled.
typedef IconAction = ({
  IconData icon,
  String label,
  VoidCallback? onPressed,
});

/// IconActionRow — a screen's secondary actions (retake, copy, share, export)
/// as a centred row of round icon buttons, the way Instagram and TikTok draw
/// them, instead of full-width text buttons. Each carries its label as the
/// accessibility name.
class IconActionRow extends StatelessWidget {
  const IconActionRow({required this.actions, super.key});

  final List<IconAction> actions;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        for (final action in actions)
          AppIconButton(
            icon: action.icon,
            semanticLabel: action.label,
            size: AppIconButtonSize.l,
            onPressed: action.onPressed,
          ),
      ],
    );
  }
}
