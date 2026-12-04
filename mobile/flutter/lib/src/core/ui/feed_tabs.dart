import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// AppFeedTabs — the Figma `Feed Tabs` row (29:654): text tabs such as
/// Following, For You and Runways, each a 72 x 48 Tab Item with a 20 x 2
/// accent indicator above the label. The tabs sit centred, 8 px apart.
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
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        for (final (value, label) in tabs)
          _FeedTab(
            label: label,
            active: value == selected,
            onPressed: () => onChanged(value),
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
    final radius = BorderRadius.circular(radii.md);

    return AppPressable(
      onPressed: onPressed,
      semanticLabel: label,
      selected: active,
      excludeSemantics: true,
      builder: (context, state) => SizedBox(
        width: 72,
        height: 48,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s4,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 20,
                    height: 2,
                    decoration: BoxDecoration(
                      color: active ? colors.accentDefault : null,
                      borderRadius: BorderRadius.circular(radii.full),
                    ),
                  ),
                  const SizedBox(height: AppSpaceTokens.s4),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.label.copyWith(
                      color: active
                          ? colors.accentPressed
                          : colors.textSecondary,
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
