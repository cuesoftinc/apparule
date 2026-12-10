import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// AppDivider — the Figma `Divider` (625:24380): a 1 px hairline.
class AppDivider extends StatelessWidget {
  const AppDivider({this.indent = 0, super.key});

  /// Left inset, so a row divider starts under its text.
  final double indent;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      margin: EdgeInsetsDirectional.only(start: indent),
      color: context.appColors.lineHairline,
    );
  }
}
