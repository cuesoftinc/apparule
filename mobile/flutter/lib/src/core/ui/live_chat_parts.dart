import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/role_badge.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Live Comment Row` Kind axis (282:1731).
enum LiveCommentKind { comment, host }

/// LiveCommentRow — the Figma `Live Comment Row` (282:1731): a 24 px
/// avatar, the name (with a violet Host tag for the host) and the text, on
/// media. Comments fade after 8 s (SI-4); the owner removes the row.
class LiveCommentRow extends StatelessWidget {
  const LiveCommentRow({
    required this.name,
    required this.image,
    required this.text,
    this.kind = LiveCommentKind.comment,
    this.hostLabel,
    this.pressVerified = false,
    this.buyerVerified = false,
    this.onPressVerified,
    super.key,
  });

  final String name;
  final ImageProvider<Object>? image;
  final String text;
  final LiveCommentKind kind;
  final String? hostLabel;

  /// The commenter is verified press or a verified buyer: a mark by the name.
  final bool pressVerified;
  final bool buyerVerified;

  /// Opens the commenter's press profile from the press mark.
  final VoidCallback? onPressVerified;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Avatar(name: name, size: AvatarSize.xs, image: image),
          const SizedBox(width: AppSpaceTokens.s8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.label.copyWith(color: colors.textOnMedia),
                      ),
                    ),
                    if (pressVerified || buyerVerified) ...<Widget>[
                      const SizedBox(width: AppSpaceTokens.s6),
                      RoleVerifiedMarks(
                        pressVerified: pressVerified,
                        buyerVerified: buyerVerified,
                        onPressedPress: onPressVerified,
                      ),
                    ],
                    if (kind == LiveCommentKind.host) ...<Widget>[
                      const SizedBox(width: AppSpaceTokens.s6),
                      Container(
                        height: 18,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpaceTokens.s8,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.violetSoft,
                          borderRadius: BorderRadius.circular(
                            context.appRadii.full,
                          ),
                        ),
                        child: Text(
                          hostLabel ?? context.l10n.eventsHost,
                          style: type.caption.copyWith(
                            color: AppFixedColors.darkInk,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  text,
                  style: type.body.copyWith(color: colors.textOnMedia),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// LiveComposer — the Figma `Live Composer` (282:1766): the outlined
/// comment field with a heart and a send. Disabled when comments are off
/// or the viewer is restricted.
class LiveComposer extends StatelessWidget {
  const LiveComposer({
    required this.controller,
    required this.onSend,
    required this.onHeart,
    this.enabled = true,
    this.hint,
    super.key,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSend;
  final VoidCallback? onHeart;
  final bool enabled;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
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
                border: Border.all(color: colors.textOnMediaSoft),
              ),
              child: TextField(
                controller: controller,
                enabled: enabled,
                textInputAction: TextInputAction.send,
                onSubmitted: (value) {
                  if (value.trim().isNotEmpty) onSend(value.trim());
                },
                style: type.body.copyWith(color: colors.textOnMedia),
                cursorColor: colors.textOnMedia,
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: hint ?? context.l10n.liveViewerComment,
                  hintStyle: type.body.copyWith(color: colors.textOnMediaSoft),
                ),
              ),
            ),
          ),
          AppTapArea(
            onPressed: enabled ? onHeart : null,
            radius: BorderRadius.circular(context.appRadii.full),
            semanticLabel: context.l10n.liveViewerHeart,
            builder: (context, state) => SizedBox.square(
              dimension: 44,
              child: Icon(AppIcons.heart, size: 24, color: colors.textOnMedia),
            ),
          ),
          AppTapArea(
            onPressed: enabled
                ? () {
                    final value = controller.text.trim();
                    if (value.isNotEmpty) onSend(value);
                  }
                : null,
            radius: BorderRadius.circular(context.appRadii.full),
            semanticLabel: context.l10n.sendToSend,
            builder: (context, state) => SizedBox.square(
              dimension: 44,
              child: Icon(
                AppIcons.messages,
                size: 24,
                color: colors.textOnMedia,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Figma `Live Reaction` Kind axis (282:1774).
enum LiveReactionKind {
  heart('💜'),
  applause('👏'),
  fire('🔥');

  const LiveReactionKind(this.emoji);

  final String emoji;
}

/// LiveReaction — the Figma `Live Reaction` (282:1774): one 44 px reaction.
/// [floating] draws it rising and fading over 1.2 s (SI-4) from the rail
/// to the top of the comments; reduced motion shows it still.
class LiveReaction extends StatefulWidget {
  const LiveReaction({
    required this.kind,
    this.floating = false,
    this.onPressed,
    super.key,
  });

  final LiveReactionKind kind;
  final bool floating;
  final VoidCallback? onPressed;

  /// How long a floating reaction lives.
  static const Duration life = Duration(milliseconds: 1200);

  @override
  State<LiveReaction> createState() => _LiveReactionState();
}

class _LiveReactionState extends State<LiveReaction>
    with SingleTickerProviderStateMixin {
  late final AnimationController _life;

  @override
  void initState() {
    super.initState();
    _life = AnimationController(vsync: this, duration: LiveReaction.life);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.floating && !context.reduceMotion && !_life.isAnimating) {
      unawaited(_life.forward());
    }
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glyph = Text(widget.kind.emoji, style: const TextStyle(fontSize: 24));
    if (widget.floating) {
      return AnimatedBuilder(
        animation: _life,
        builder: (context, child) => Opacity(
          opacity: 1 - _life.value,
          child: Transform.translate(
            offset: Offset(0, -120 * _life.value),
            child: child,
          ),
        ),
        child: SizedBox.square(dimension: 44, child: Center(child: glyph)),
      );
    }
    return AppTapArea(
      onPressed: widget.onPressed,
      radius: BorderRadius.circular(context.appRadii.full),
      semanticLabel: switch (widget.kind) {
        LiveReactionKind.heart => context.l10n.uiBReactHeart,
        LiveReactionKind.applause => context.l10n.uiBReactApplause,
        LiveReactionKind.fire => context.l10n.uiBReactFire,
      },
      builder: (context, state) =>
          SizedBox.square(dimension: 44, child: Center(child: glyph)),
    );
  }
}
