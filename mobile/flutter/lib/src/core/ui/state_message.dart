import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Empty State` (284:2072) and `Error State` (284:2092) kinds.
enum StateMessageKind { empty, error }

/// StateMessage — the Figma `Empty State` and `Error State`: a 64 px icon
/// disc (accent tint for empty, raised for error), a Heading title, a Body
/// line up to 280 px wide and an optional 160 x 44 button (raised for empty,
/// accent for error), centred, with 24 px side and 32 px vertical padding and
/// 12 px between the parts.
class StateMessage extends StatelessWidget {
  const StateMessage({
    required this.kind,
    required this.icon,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    super.key,
  });

  /// A failed load: one plain sentence and one Retry, with the offline glyph
  /// when there is no connection. Wrap it in a `Center` to centre it in a body.
  factory StateMessage.loadFailed(
    BuildContext context, {
    required String message,
    required VoidCallback? onRetry,
    String? retryLabel,
    bool offline = false,
  }) => StateMessage(
    kind: StateMessageKind.error,
    icon: offline ? AppIcons.wifiOff : AppIcons.alert,
    title: message,
    actionLabel: retryLabel ?? context.l10n.screenRetry,
    onAction: onRetry,
  );

  final StateMessageKind kind;
  final IconData icon;
  final String title;
  final String? body;

  /// The button shows only when both [actionLabel] and [onAction] are set.
  final String? actionLabel;
  final VoidCallback? onAction;

  /// A quiet second button under the first, drawn only with [actionLabel].
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final empty = kind == StateMessageKind.empty;
    final action = actionLabel != null && onAction != null;
    final secondary = action && secondaryLabel != null && onSecondary != null;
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
              size: AppIconTokens.lg,
              color: empty ? colors.accentDefault : colors.stateDanger,
            ),
          ),
          Text(
            title,
            textAlign: TextAlign.center,
            style: type.heading.copyWith(color: colors.textPrimary),
          ),
          if (body != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Text(
                body!,
                textAlign: TextAlign.center,
                style: type.body.copyWith(color: colors.textSecondary),
              ),
            ),
          if (action)
            _StateButton(
              label: actionLabel!,
              onPressed: onAction!,
              filled: !empty,
            ),
          if (secondary)
            _StateButton(
              label: secondaryLabel!,
              onPressed: onSecondary!,
              filled: false,
              quiet: true,
            ),
        ],
      ),
    );
  }
}

/// The 160 x 44 state button, the Figma fixed width: a label up to 144 px
/// wide sits centred in it, a longer one widens it rather than clips. iOS
/// draws the 12 px radius and Button label; Android the pill and Body Strong
/// label (the Figma Android frames).
class _StateButton extends StatelessWidget {
  const _StateButton({
    required this.label,
    required this.onPressed,
    required this.filled,
    this.quiet = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool filled;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final ios = AppPlatform.resolve(context).isIos;
    final radius = BorderRadius.circular(
      ios ? context.appRadii.md : context.appRadii.full,
    );
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: label,
      builder: (context, state) => Container(
        constraints: const BoxConstraints(minWidth: 160, minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s8),
        decoration: BoxDecoration(
          color: filled
              ? colors.accentDefault
              : quiet
              ? null
              : colors.bgRaised,
          borderRadius: radius,
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            label,
            maxLines: 1,
            style: (ios ? type.button : type.bodyStrong).copyWith(
              color: filled ? colors.textOnAccent : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
