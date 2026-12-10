import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Story Reply Bar` State axis (276:1032).
enum StoryReplyState { defaultState, focus, sent }

/// StoryReplyBar — the Figma `Story Reply Bar` (276:1032): a 44 px outlined
/// field with a like and a share. A reply is a direct message with a story
/// reference (D67); after sending it shows [sentLabel].
class StoryReplyBar extends StatelessWidget {
  const StoryReplyBar({
    required this.controller,
    required this.onSend,
    required this.onLike,
    required this.onShare,
    this.state = StoryReplyState.defaultState,
    this.hint,
    this.sentLabel,
    this.liked = false,
    this.focusNode,
    super.key,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSend;
  final VoidCallback onLike;

  /// Share, with the Share button's own context so the iPad popover points
  /// at it.
  final ValueChanged<BuildContext> onShare;
  final StoryReplyState state;
  final String? hint;
  final String? sentLabel;
  final bool liked;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final focus = state == StoryReplyState.focus;
    final sent = state == StoryReplyState.sent;
    return SizedBox(
      height: 44,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              alignment: AlignmentDirectional.centerStart,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(context.appRadii.full),
                border: Border.all(
                  color: focus ? colors.textOnMedia : colors.textOnMediaSoft,
                  width: focus ? 2 : 1,
                ),
              ),
              child: sent
                  ? Text(
                      sentLabel ?? context.l10n.storyReplySent,
                      style: type.body.copyWith(color: colors.textOnMediaSoft),
                    )
                  : TextField(
                      controller: controller,
                      focusNode: focusNode,
                      style: type.body.copyWith(color: colors.textOnMedia),
                      cursorColor: colors.textOnMedia,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (value) {
                        if (value.trim().isNotEmpty) onSend(value.trim());
                      },
                      decoration: InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                        hintText: hint ?? context.l10n.storyReplyHint,
                        hintStyle: type.body.copyWith(
                          color: colors.textOnMediaSoft,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s4),
          MediaAction(
            kind: MediaActionKind.like,
            layout: MediaActionLayout.rail,
            active: liked,
            onPressed: onLike,
            semanticLabel: context.l10n.storyLikeLabel,
          ),
          Builder(
            builder: (button) => MediaAction(
              kind: MediaActionKind.share,
              layout: MediaActionLayout.rail,
              onPressed: () => onShare(button),
              semanticLabel: context.l10n.storyShareLabel,
            ),
          ),
        ],
      ),
    );
  }
}
