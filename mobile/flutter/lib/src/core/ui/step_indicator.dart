import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// AppStepIndicator — the Figma `Step Indicator` set (18:113): a row of 3 px
/// segments, filled up to [step], and a secondary-text Body [label] such as
/// "Step 1 of 2 · Front Photo".
class AppStepIndicator extends StatelessWidget {
  const AppStepIndicator({
    required this.step,
    required this.label,
    this.steps = 2,
    super.key,
  }) : assert(steps > 0, 'steps must be positive'),
       assert(step >= 1 && step <= steps, 'step is 1-based and within steps');

  /// The current step, 1-based.
  final int step;

  /// The total number of steps (Figma draws 2).
  final int steps;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    return Semantics(
      label: label,
      value: '$step / $steps',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              for (var i = 1; i <= steps; i++) ...<Widget>[
                if (i > 1) const SizedBox(width: AppSpaceTokens.s6),
                Expanded(
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: i <= step
                          ? colors.accentDefault
                          : colors.lineHairline,
                      borderRadius: BorderRadius.circular(radii.full),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: typography.body.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// AppStepFrame — a step indicator pinned above a step's body: the indicator
/// keeps its own band with a gap under it, and the body (a scrolling form)
/// is clipped to the room below, so rows scroll under the band and never
/// into the indicator's label.
class AppStepFrame extends StatelessWidget {
  const AppStepFrame({
    required this.indicator,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(
      AppLayoutTokens.pageMargin,
      AppSpaceTokens.s12,
      AppLayoutTokens.pageMargin,
      0,
    ),
    super.key,
  });

  /// The [AppStepIndicator].
  final Widget indicator;

  /// The step body; it fills the room under the indicator.
  final Widget child;

  /// The room around the indicator; the gap under it is added.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: padding.add(
            const EdgeInsets.only(bottom: AppSpaceTokens.s12),
          ),
          child: indicator,
        ),
        Expanded(child: ClipRect(child: child)),
      ],
    );
  }
}
