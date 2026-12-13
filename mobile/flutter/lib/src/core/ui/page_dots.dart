import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// AppPageDots — the Figma `Page Dots` set (231:1502): [count] dots, the
/// [page] one drawn as a 24 x 8 accent pill and the rest as 8 px strong-line
/// dots. [page] is 1-based.
class AppPageDots extends StatelessWidget {
  const AppPageDots({required this.page, this.count = 5, super.key})
    : assert(count > 0, 'count must be positive'),
      assert(page >= 1 && page <= count, 'page is 1-based and within count');

  final int page;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;

    return Semantics(
      label: '$page / $count',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          for (var i = 1; i <= count; i++)
            Container(
              width: i == page ? 24 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i == page ? colors.accentDefault : colors.lineStrong,
                borderRadius: BorderRadius.circular(radii.full),
              ),
            ),
        ],
      ),
    );
  }
}
