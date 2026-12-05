import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Toast` Kind axis (284:2036).
enum ToastKind { success, error, info }

/// AppToast — the Figma `Toast` set (284:2036): a short confirmation such
/// as "Repost removed" with an optional Undo. iOS draws a floating glass
/// pill; Android a flat snackbar bar (C42). Error uses the danger ink on
/// the text only (D91).
class AppToast extends StatelessWidget {
  const AppToast({
    required this.message,
    this.kind = ToastKind.info,
    this.actionLabel,
    this.onAction,
    this.platform,
    super.key,
  });

  final String message;
  final ToastKind kind;
  final String? actionLabel;
  final VoidCallback? onAction;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final ios = AppPlatform.resolve(context, platform).isIos;
    final glyph = switch (kind) {
      ToastKind.success => AppIcons.circleCheck,
      ToastKind.error => AppIcons.alert,
      ToastKind.info => AppIcons.sparkles,
    };
    final ink = ios ? colors.textOnMedia : colors.textPrimary;
    final accent = kind == ToastKind.error
        ? (ios ? colors.stateDanger : colors.stateDanger)
        : ios
        ? colors.violetSoft
        : colors.accentPressed;
    return Semantics(
      liveRegion: true,
      label: message,
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s16,
          vertical: AppSpaceTokens.s8,
        ),
        decoration: BoxDecoration(
          color: ios ? colors.glassPill : colors.bgRaised,
          borderRadius: BorderRadius.circular(
            ios ? context.appRadii.full : context.appRadii.sm,
          ),
          border: ios
              ? Border.all(color: colors.glassRim)
              : Border.all(color: colors.lineHairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(glyph, size: 18, color: accent),
            const SizedBox(width: AppSpaceTokens.s8),
            Flexible(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: type.bodyStrong.copyWith(color: ink),
              ),
            ),
            if (actionLabel != null) ...<Widget>[
              const SizedBox(width: AppSpaceTokens.s8),
              AppTapArea(
                onPressed: onAction,
                radius: BorderRadius.circular(context.appRadii.full),
                semanticLabel: actionLabel,
                builder: (context, state) => ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 44,
                    minWidth: 44,
                  ),
                  child: Center(
                    child: Text(
                      actionLabel!,
                      style: type.label.copyWith(color: accent),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
