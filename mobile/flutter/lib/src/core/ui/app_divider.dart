import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// AppDivider — the Figma `Divider` (625:24380): a 1 px hairline.
class AppDivider extends StatelessWidget {
  const AppDivider({this.indent = 0, this.vertical = false, super.key});

  /// Left inset, so a row divider starts under its text.
  final double indent;

  /// A 1 px vertical rule that fills the height it is given.
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    if (vertical) {
      return ColoredBox(
        color: context.appColors.lineHairline,
        child: const SizedBox(width: 1, height: double.infinity),
      );
    }
    return Container(
      height: 1,
      margin: EdgeInsetsDirectional.only(start: indent),
      color: context.appColors.lineHairline,
    );
  }
}
