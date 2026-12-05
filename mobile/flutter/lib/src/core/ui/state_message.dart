import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Empty State` (284:2072) and `Error State` (284:2092) kinds.
enum StateMessageKind { empty, error }

/// StateMessage — the Figma `Empty State` and `Error State`: a 64 px icon
/// disc (accent tint for empty, raised for error), a Heading title, a 280 px
/// Body line and an optional 160 x 44 button (raised for empty, accent for
/// error), centred.
class StateMessage extends StatelessWidget {
  const StateMessage({
    required this.kind,
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final StateMessageKind kind;
  final IconData icon;
  final String title;
  final String body;

  /// The one button; the Figma Empty State may have none.
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final empty = kind == StateMessageKind.empty;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s24,
        vertical: AppSpaceTokens.s32,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: empty ? colors.accentTint : colors.bgRaised,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: 28,
              color: empty ? colors.accentDefault : colors.stateDanger,
            ),
          ),
          Text(
            title,
            textAlign: TextAlign.center,
            style: type.heading.copyWith(color: colors.textPrimary),
          ),
          SizedBox(
            width: 280,
            child: Text(
              body,
              textAlign: TextAlign.center,
              style: type.body.copyWith(color: colors.textSecondary),
            ),
          ),
          if (actionLabel != null && onAction != null)
            AppTapArea(
              onPressed: onAction,
              radius: BorderRadius.circular(context.appRadii.md),
              semanticLabel: actionLabel,
              builder: (context, state) => Container(
                width: 160,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: empty ? colors.bgRaised : colors.accentDefault,
                  borderRadius: BorderRadius.circular(context.appRadii.md),
                ),
                child: Text(
                  actionLabel!,
                  maxLines: 1,
                  style: type.button.copyWith(
                    color: empty ? colors.textPrimary : colors.textOnAccent,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
