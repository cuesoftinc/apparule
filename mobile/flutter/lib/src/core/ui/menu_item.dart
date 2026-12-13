import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Menu Item` Kind axis (284:1864).
enum MenuItemKind { defaultKind, destructive }

/// MenuItem — the Figma `Menu Item` set (284:1864): a 52 px row in a
/// sheet menu (Create, post options, ad menu, message actions): a glyph,
/// a label and an optional detail line. Destructive items use the danger
/// ink (D91).
class MenuItem extends StatelessWidget {
  const MenuItem({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.detail,
    this.kind = MenuItemKind.defaultKind,
    this.dense = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final String? detail;
  final MenuItemKind kind;

  /// The 48 px row of the Message Actions sheet and New Message: a 20 px
  /// glyph, 12 px gap and a regular Body label.
  final bool dense;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final danger = kind == MenuItemKind.destructive;
    final ink = danger ? colors.stateDanger : colors.textPrimary;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: detail == null ? label : '$label, $detail',
      builder: (context, state) => ConstrainedBox(
        constraints: BoxConstraints(minHeight: dense ? 48 : 56),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppLayoutTokens.pageMargin,
            vertical: dense ? AppSpaceTokens.s4 : AppSpaceTokens.s8,
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: dense ? 20 : 24, color: ink),
              SizedBox(width: dense ? AppSpaceTokens.s12 : AppSpaceTokens.s16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (dense ? type.body : type.bodyStrong).copyWith(
                        color: ink,
                      ),
                    ),
                    if (detail != null)
                      Text(
                        detail!,
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
