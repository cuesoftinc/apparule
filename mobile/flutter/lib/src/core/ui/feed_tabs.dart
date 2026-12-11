import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// AppFeedTabs — the Figma `Feed Tabs` row (483:2470): text tabs such as
/// Following and For You, each 48 high with 12 px sides, the label in Body
/// Strong and a 24 x 3 accent underline below it. The tabs sit centred, side
/// by side.
class AppFeedTabs<T> extends StatelessWidget {
  const AppFeedTabs({
    required this.tabs,
    required this.selected,
    required this.onChanged,
    super.key,
  }) : assert(tabs.length > 1, 'feed tabs need 2+ tabs');

  /// Each tab's value mapped to its visible label, in order.
  final List<(T, String)> tabs;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        for (final (value, label) in tabs)
          Flexible(
            child: _FeedTab(
              label: label,
              active: value == selected,
              onPressed: () => onChanged(value),
            ),
          ),
      ],
    );
  }
}

class _FeedTab extends StatelessWidget {
  const _FeedTab({
    required this.label,
    required this.active,
    required this.onPressed,
  });

  final String label;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(AppRadiusTokens.md);

    return AppPressable(
      onPressed: onPressed,
      semanticLabel: label,
      selected: active,
      excludeSemantics: true,
      builder: (context, state) => SizedBox(
        height: AppLayoutTokens.touchTarget,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s12,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.bodyStrong.copyWith(
                      color: active ? colors.textPrimary : colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpaceTokens.s4),
                  Container(
                    width: 24,
                    height: 3,
                    decoration: BoxDecoration(
                      color: active ? colors.accentDefault : null,
                      borderRadius: BorderRadius.circular(radii.full),
                    ),
                  ),
                ],
              ),
            ),
            ...appControlOverlays(context, state, radius: radius),
          ],
        ),
      ),
    );
  }
}
