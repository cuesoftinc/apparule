import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart' show ButtonSize;
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/text_field.dart' show kFieldMinHeight;
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// SkeletonField — the loading drawing of an `AppTextField`: the label line
/// over the 48 px box, and under it the helper line when the field has one.
class SkeletonField extends StatelessWidget {
  const SkeletonField({this.labelWidth = 80, this.helper = false, super.key});

  final double labelWidth;
  final bool helper;

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SkeletonTextLine(style: type.label, width: labelWidth),
          const SizedBox(height: AppSpaceTokens.s8),
          Skeleton.block(
            width: double.infinity,
            height: kFieldMinHeight,
            radius: context.appRadii.md,
          ),
          if (helper) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s8),
            SkeletonTextLine(style: type.caption, width: 220),
          ],
        ],
      ),
    );
  }
}

/// A button placeholder the shape of the loaded button of [size]: its
/// height and the platform's corner, [width] or the room it is given.
class SkeletonButton extends StatelessWidget {
  const SkeletonButton({this.size = ButtonSize.md, this.width, super.key});

  final ButtonSize size;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final radii = context.appRadii;
    return ExcludeSemantics(
      child: Skeleton.block(
        width: width ?? double.infinity,
        height: size == ButtonSize.sm
            ? AppIconButton.touchTarget
            : AppLayoutTokens.controlHeight,
        radius: AppPlatform.resolve(context).isIos ? radii.md : radii.full,
      ),
    );
  }
}
