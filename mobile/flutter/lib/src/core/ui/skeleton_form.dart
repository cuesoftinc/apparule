import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// SkeletonForm — the loading form of Figma Edit Profile · Loading
/// (1045:213313): a label line over a 52 px field, [count] times, [gap] px
/// apart, the shape of `AppTextField`. Nothing here is announced.
class SkeletonForm extends StatelessWidget {
  const SkeletonForm({
    this.count = 4,
    this.gap = AppSpaceTokens.s16,
    super.key,
  });

  final int count;

  /// Between two fields.
  final double gap;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < count; i++) ...<Widget>[
            if (i > 0) SizedBox(height: gap),
            const SkeletonField(),
          ],
        ],
      ),
    );
  }
}

/// One label line over a 52 px field.
class SkeletonField extends StatelessWidget {
  const SkeletonField({this.labelWidth = 80, super.key});

  final double labelWidth;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Skeleton.block(width: labelWidth, height: 12),
        const SizedBox(height: AppSpaceTokens.s8),
        Skeleton.block(
          width: double.infinity,
          height: 52,
          radius: context.appRadii.md,
        ),
      ],
    );
  }
}

/// A 52 px button placeholder, the shape of the pinned primary `Button`.
class SkeletonButton extends StatelessWidget {
  const SkeletonButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Skeleton.block(
        width: double.infinity,
        height: 52,
        radius: context.appRadii.md,
      ),
    );
  }
}
