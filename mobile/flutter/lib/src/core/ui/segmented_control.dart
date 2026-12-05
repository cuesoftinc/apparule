import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// AppSegmentedControl — the Figma `Segmented Control` set (17:120 iOS,
/// 36:325 Android) for a small set of exclusive choices such as Front, Side
/// and Back. iOS is a surface pill with an accent-filled selected segment;
/// Android is a 40 px outlined bar with dividers and a tinted, ticked
/// selected segment.
class AppSegmentedControl<T> extends StatelessWidget {
  const AppSegmentedControl({
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.platform,
    super.key,
  }) : assert(segments.length > 1, 'a segmented control needs 2+ segments');

  /// Each segment's value mapped to its visible label, in order.
  final List<(T, String)> segments;

  /// The selected segment's value; it must be one of [segments], so a
  /// control never draws with nothing selected.
  final T selected;

  /// Called with the tapped segment's value; `null` disables the control.
  final ValueChanged<T>? onChanged;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    assert(
      segments.any((segment) => segment.$1 == selected),
      'selected must name one of the segments',
    );
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final ios = AppPlatform.resolve(context, platform).isIos;

    final children = <Widget>[
      for (var i = 0; i < segments.length; i++) ...<Widget>[
        if (!ios && i > 0) Container(width: 1, color: colors.lineStrong),
        _Segment(
          label: segments[i].$2,
          selected: segments[i].$1 == selected,
          ios: ios,
          onPressed: onChanged == null
              ? null
              : () => onChanged!(segments[i].$1),
        ),
      ],
    ];

    if (ios) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: colors.bgSurface,
          border: Border.all(color: colors.lineHairline),
          borderRadius: BorderRadius.circular(radii.full),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpaceTokens.s4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpaceTokens.s4,
            children: children,
          ),
        ),
      );
    }
    return Container(
      height: 40,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: colors.lineStrong),
        borderRadius: BorderRadius.circular(radii.full),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.selected,
    required this.ios,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final bool ios;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(ios ? radii.full : 0);

    return AppPressable(
      onPressed: onPressed,
      semanticLabel: label,
      selected: selected,
      excludeSemantics: true,
      builder: (context, state) {
        final Widget content;
        if (ios) {
          content = Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s14,
              vertical: AppSpaceTokens.s6,
            ),
            decoration: BoxDecoration(
              color: selected ? colors.accentDefault : null,
              borderRadius: radius,
            ),
            child: Text(
              label,
              maxLines: 1,
              style: typography.label.copyWith(
                color: selected ? colors.textOnAccent : colors.textSecondary,
              ),
            ),
          );
        } else {
          content = Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
            color: selected ? colors.accentTint : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                if (selected)
                  Icon(AppIcons.check, size: 18, color: colors.accentPressed),
                Text(
                  label,
                  maxLines: 1,
                  style: typography.bodyStrong.copyWith(
                    color: selected ? colors.accentPressed : colors.textPrimary,
                  ),
                ),
              ],
            ),
          );
        }
        return appDim(
          state,
          Stack(
            clipBehavior: ios ? Clip.none : Clip.hardEdge,
            children: <Widget>[
              content,
              ...appControlOverlays(context, state, radius: radius),
            ],
          ),
        );
      },
    );
  }
}
