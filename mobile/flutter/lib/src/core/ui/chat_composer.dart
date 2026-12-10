import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Chat Composer` State axis (278:2065).
enum ChatComposerState { empty, typing, sending, disabled }

/// ChatComposer — the Figma `Chat Composer` set (278:2065): a 64 px bar
/// with a camera button (tint disc), the message field and a send button
/// that appears once there is text. iOS draws a bordered pill; Android a
/// filled pill (C42). Disabled shows [disabledHint] (messaging restricted).
class ChatComposer extends StatelessWidget {
  const ChatComposer({
    required this.controller,
    required this.onSend,
    required this.onCamera,
    this.state = ChatComposerState.empty,
    this.hint,
    this.disabledHint,
    this.showCamera = true,
    this.onLibrary,
    this.hasAttachment = false,
    this.focusNode,
    this.platform,
    this.ground,
    super.key,
  });

  /// The page ground behind the bar when it is not the Surface: the pill
  /// then draws on the Surface fill.
  final Color? ground;
  final TextEditingController controller;
  final ValueChanged<String> onSend;
  final VoidCallback? onCamera;

  /// The photo button; off where chats carry no photos.
  final bool showCamera;

  /// The photo-library button beside the camera; off when null.
  final VoidCallback? onLibrary;

  /// Photos are waiting to be sent: the send button shows without text.
  final bool hasAttachment;
  final ChatComposerState state;
  final String? hint;
  final String? disabledHint;
  final FocusNode? focusNode;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final ios = AppPlatform.resolve(context, platform).isIos;
    final disabled = state == ChatComposerState.disabled;
    final sending = state == ChatComposerState.sending;
    final radius = BorderRadius.circular(context.appRadii.full);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ground ?? colors.bgSurface,
        border: ios
            ? null
            : Border(top: BorderSide(color: colors.lineHairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s12,
            vertical: AppSpaceTokens.s8,
          ),
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final hasText =
                  controller.text.trim().isNotEmpty || hasAttachment;
              return Container(
                constraints: const BoxConstraints(minHeight: 48),
                decoration: BoxDecoration(
                  color: ground != null
                      ? colors.bgSurface
                      : ios
                      ? null
                      : colors.bgRaised,
                  borderRadius: radius,
                ),
                foregroundDecoration: ios
                    ? BoxDecoration(
                        borderRadius: radius,
                        border: Border.all(color: colors.lineHairline),
                      )
                    : null,
                child: Row(
                  children: <Widget>[
                    if (onLibrary != null)
                      _AttachButton(
                        icon: AppIcons.image,
                        label: context.l10n.chatAttachLibrary,
                        onPressed: disabled ? null : onLibrary,
                        radius: radius,
                      ),
                    if (showCamera)
                      AppTapArea(
                        onPressed: disabled ? null : onCamera,
                        radius: radius,
                        semanticLabel: context.l10n.chatAttachCamera,
                        builder: (context, s) => Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: colors.accentTint,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              AppIcons.camera,
                              size: 20,
                              color: colors.accentPressed,
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: TextField(
                        controller: controller,
                        focusNode: focusNode,
                        enabled: !disabled,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (value) {
                          if ((value.trim().isNotEmpty || hasAttachment) &&
                              !sending) {
                            onSend(value.trim());
                          }
                        },
                        style: type.body.copyWith(color: colors.textPrimary),
                        cursorColor: colors.accentDefault,
                        decoration: InputDecoration(
                          isCollapsed: true,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: AppSpaceTokens.s8,
                            vertical: AppSpaceTokens.s12,
                          ),
                          hintText: disabled
                              ? (disabledHint ??
                                    context.l10n.chatComposerBlocked)
                              : (hint ?? context.l10n.chatComposerHint),
                          hintStyle: type.body.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    if (hasText || sending)
                      AppTapArea(
                        onPressed: sending || disabled
                            ? null
                            : () => onSend(controller.text.trim()),
                        radius: radius,
                        semanticLabel: context.l10n.sendToSend,
                        builder: (context, s) => SizedBox.square(
                          dimension: 48,
                          child: Center(
                            child: sending
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Icon(
                                    AppIcons.arrowUp,
                                    size: 22,
                                    color: colors.accentPressed,
                                  ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AttachButton extends StatelessWidget {
  const _AttachButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.radius,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: label,
      builder: (context, s) => Container(
        width: 48,
        height: 48,
        alignment: Alignment.center,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: colors.accentTint,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 20, color: colors.accentPressed),
        ),
      ),
    );
  }
}
