import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The height a line of [style] takes.
double skeletonLineHeight(TextStyle style) =>
    (style.fontSize ?? 14) * (style.height ?? 1.2);

/// One line of text: a bar of [width] in the line box [style] gives, so the
/// rows and blocks around it sit where the real text puts them.
class SkeletonTextBar extends StatelessWidget {
  const SkeletonTextBar({required this.style, this.width = 120, super.key});

  final TextStyle style;
  final double width;

  @override
  Widget build(BuildContext context) {
    final line = skeletonLineHeight(style);
    final bar = (style.fontSize ?? 14).clamp(0, line).toDouble();
    return SizedBox(
      height: line,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Skeleton.block(width: width, height: bar),
      ),
    );
  }
}

/// A paragraph of [lines] lines of [style], the last [lastFraction] of the
/// width.
class SkeletonParagraph extends StatelessWidget {
  const SkeletonParagraph({
    required this.style,
    this.lines = 3,
    this.lastFraction = 0.6,
    super.key,
  });

  final TextStyle style;
  final int lines;
  final double lastFraction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (var i = 0; i < lines; i++)
          SkeletonTextBar(
            style: style,
            width: i == lines - 1 ? box.maxWidth * lastFraction : box.maxWidth,
          ),
      ],
    ),
  );
}

/// An `AppTextField` before it loads: its label line, the 8 px gap and the
/// [height] box ([kFieldMinHeight], or taller for a multi-line field).
class SkeletonLabeledField extends StatelessWidget {
  const SkeletonLabeledField({
    this.labelWidth = 96,
    this.height = kFieldMinHeight,
    super.key,
  });

  final double labelWidth;
  final double height;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      SkeletonTextBar(style: context.appType.label, width: labelWidth),
      const SizedBox(height: AppSpaceTokens.s8),
      Skeleton.block(
        width: double.infinity,
        height: height,
        radius: context.appRadii.md,
      ),
    ],
  );
}

/// A `Button` before it loads: the [size]'s height, the corners the button
/// draws on this platform, full width when `expand`.
class SkeletonPillButton extends StatelessWidget {
  const SkeletonPillButton({
    this.size = ButtonSize.md,
    this.width,
    super.key,
  });

  final ButtonSize size;

  /// Null fills the width.
  final double? width;

  @override
  Widget build(BuildContext context) {
    final radii = context.appRadii;
    final ios = AppPlatform.resolve(context).isIos;
    return Skeleton.block(
      width: width ?? double.infinity,
      height: size == ButtonSize.sm ? 44 : AppLayoutTokens.controlHeight,
      radius: ios ? radii.md : radii.full,
    );
  }
}

/// An `AppFlatRow` before it loads: the 60 px row, 20 px sides, a 24 px glyph,
/// a title line over a caption line, a trailing value and a chevron.
class SkeletonFlatRow extends StatelessWidget {
  const SkeletonFlatRow({
    this.icon = true,
    this.detail = true,
    this.value = false,
    this.chevron = true,
    super.key,
  });

  final bool icon;
  final bool detail;
  final bool value;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppLayoutTokens.rowHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppLayoutTokens.pageMargin,
          vertical: AppSpaceTokens.s8,
        ),
        child: Row(
          spacing: AppSpaceTokens.s16,
          children: <Widget>[
            if (icon)
              const Skeleton.block(
                width: AppIconTokens.md,
                height: AppIconTokens.md,
                radius: 6,
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpaceTokens.s2,
                children: <Widget>[
                  SkeletonTextBar(style: type.body, width: 160),
                  if (detail) SkeletonTextBar(style: type.caption, width: 110),
                ],
              ),
            ),
            if (value) const Skeleton.block(width: 56, height: 12),
            if (chevron)
              const Skeleton.block(
                width: AppIconTokens.small,
                height: AppIconTokens.small,
                radius: 4,
              ),
          ],
        ),
      ),
    );
  }
}

/// [rows] [SkeletonFlatRow]s in a column.
class SkeletonFlatRows extends StatelessWidget {
  const SkeletonFlatRows({
    this.rows = 6,
    this.icon = true,
    this.detail = true,
    this.value = false,
    this.chevron = true,
    super.key,
  });

  final int rows;
  final bool icon;
  final bool detail;
  final bool value;
  final bool chevron;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Column(
      children: <Widget>[
        for (var i = 0; i < rows; i++)
          SkeletonFlatRow(
            icon: icon,
            detail: detail,
            value: value,
            chevron: chevron,
          ),
      ],
    ),
  );
}
