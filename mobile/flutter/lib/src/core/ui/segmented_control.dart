import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// AppSegmentedControl — the Figma `Segmented Control` set (17:120 iOS,
/// 36:325 Android) for a small set of exclusive choices such as Front, Side
/// and Back, or Primary and Requests. iOS is a row of 44 px segments, each a
/// 36 px pill with the selected one on the accent tint; Android is a 44 px
/// outlined bar with dividers and a tinted, ticked selected segment.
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
      'selected must name one of the segments', // l10n-ok
    );
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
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

    // A segmented control keeps its segments on one line: the label scale
    // stops at 1.3.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: _segmentedFrame(context, children: children, ios: ios),
    );
  }
}

Widget _segmentedFrame(
  BuildContext context, {
  required List<Widget> children,
  required bool ios,
}) {
  final colors = Theme.of(context).extension<AppColors>()!;
  final radii = Theme.of(context).extension<AppRadii>()!;
  if (ios) {
    return Row(mainAxisSize: MainAxisSize.min, children: children);
  }
  // The hairline is drawn over the bar, so it never narrows a 44 px segment.
  return Container(
    height: 44,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radii.full),
    ),
    foregroundDecoration: BoxDecoration(
      border: Border.all(color: colors.lineHairline),
      borderRadius: BorderRadius.circular(radii.full),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: children),
  );
}

/// AppSegmentedAction — a one-segment [AppSegmentedControl] that is a button
/// (Reset View beside Front, Side and Back): the same frame, 44 px height,
/// radius, hairline and label as the control it sits with, never selected.
class AppSegmentedAction extends StatelessWidget {
  const AppSegmentedAction({
    required this.label,
    required this.onPressed,
    this.platform,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final ios = AppPlatform.resolve(context, platform).isIos;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: _segmentedFrame(
        context,
        ios: ios,
        children: <Widget>[
          _Segment(
            label: label,
            selected: false,
            ios: ios,
            onPressed: onPressed,
          ),
        ],
      ),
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
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s4),
            alignment: Alignment.center,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s14,
              ),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? colors.accentTint : null,
                borderRadius: radius,
              ),
              child: Text(
                label,
                maxLines: 1,
                style: typography.label.copyWith(
                  color: selected ? colors.textPrimary : colors.textSecondary,
                ),
              ),
            ),
          );
        } else {
          content = Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
            color: selected ? colors.accentTint : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                if (selected)
                  Icon(
                    AppIcons.check,
                    size: AppIconTokens.compact,
                    color: colors.accentPressed,
                  ),
                Text(
                  label,
                  maxLines: 1,
                  style: typography.bodyStrong.copyWith(
                    color: colors.textPrimary,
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
