import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// How long a toast without an action stays up.
const Duration kToastDuration = Duration(seconds: 4);

/// How long a toast with an action stays up: a little longer so the action
/// can be reached.
const Duration kToastActionDuration = Duration(seconds: 6);

/// The Figma `Toast` frame width on a 393 phone (361).
const double _toastMaxWidth = 361;

/// The gap between a floating toast and the bar or edge below it.
const double _toastBottomGap = AppSpaceTokens.s8;

/// Shows [message] as an [AppToast] through the nearest `ScaffoldMessenger`.
/// The one way a screen toasts: a raw `SnackBar` is never drawn elsewhere
/// (a `SnackBar` with an action never leaves on its own).
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showAppToast(
  BuildContext context,
  String message, {
  ToastKind kind = ToastKind.info,
  String? actionLabel,
  VoidCallback? onAction,
}) => showAppToastOn(
  ScaffoldMessenger.of(context),
  message,
  kind: kind,
  actionLabel: actionLabel,
  onAction: onAction,
);

/// [showAppToast] on a messenger captured before an await, so the toast
/// still shows once the screen's context has moved on.
///
/// It leaves after [kToastDuration] ([kToastActionDuration] with an action)
/// and on a swipe down, and replaces the toast on screen. With a screen
/// reader on, a toast that has an action stays until it is dismissed, as the
/// platform guidance says; reduced motion shows and hides it without the
/// slide. A floating toast sits above the floating tab bar, because the shell
/// scaffold lays it out above its bottom navigation bar.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showAppToastOn(
  ScaffoldMessengerState messenger,
  String message, {
  ToastKind kind = ToastKind.info,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final media = MediaQuery.maybeOf(messenger.context);
  final hasAction = actionLabel != null;
  messenger.removeCurrentSnackBar();
  return messenger.showSnackBar(
    SnackBar(
      content: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _toastMaxWidth),
          child: SizedBox(
            width: double.infinity,
            child: AppToast(
              message: message,
              kind: kind,
              actionLabel: actionLabel,
              onAction: hasAction
                  ? () {
                      messenger.hideCurrentSnackBar();
                      onAction?.call();
                    }
                  : null,
            ),
          ),
        ),
      ),
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppFixedColors.clear,
      elevation: 0,
      padding: EdgeInsets.zero,
      margin: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        0,
        AppSpaceTokens.s16,
        _toastBottomGap,
      ),
      shape: const RoundedRectangleBorder(),
      clipBehavior: Clip.none,
      duration: hasAction ? kToastActionDuration : kToastDuration,
      persist: hasAction && (media?.accessibleNavigation ?? false),
      dismissDirection: DismissDirection.down,
    ),
    snackBarAnimationStyle: (media?.disableAnimations ?? false)
        ? AnimationStyle.noAnimation
        : null,
  );
}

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
    // A toast with an action keeps its children's semantics so the action
    // stays reachable by a screen reader.
    return Semantics(
      liveRegion: true,
      label: actionLabel == null ? message : null,
      excludeSemantics: actionLabel == null,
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
            Icon(glyph, size: AppIconTokens.compact, color: accent),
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
