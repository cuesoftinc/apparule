import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/quick_reactions.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The composer's states: Empty and Typing follow the text, Sending shows
/// the spinner in place of Send, Disabled greys the whole bar (messaging
/// restricted, comments off), Sent shows [AppComposer.sentLabel] in place of
/// the field (a story reply that went out).
enum AppComposerState { empty, typing, sending, disabled, sent }

/// Where the composer sits: the glass of a page, or the dark glass over
/// photos and video (reels, stories, live).
enum AppComposerVariant { surface, onMedia }

/// AppComposer — the one floating composer every message, comment and reply
/// bar draws: a pill on [FloatingGlass] at least [AppLayoutTokens
/// .composerHeight] tall that grows to [AppLayoutTokens.composerMaxLines]
/// lines, with the [leading] slot (the camera and library buttons of a chat,
/// the viewer's avatar of a comment), the field, the [trailing] actions (a
/// heart, a like and share) and an accent Send that shows once there is text
/// or an attachment. Place it in a `FloatingBarHost` (or `AppScreen.bottomBar`)
/// so it floats above the keyboard and the bottom edge with the list's last
/// item clear of it.
class AppComposer extends StatefulWidget {
  const AppComposer({
    required this.controller,
    required this.onSend,
    required this.hint,
    this.variant = AppComposerVariant.surface,
    this.state = AppComposerState.empty,
    this.disabledHint,
    this.sentLabel,
    this.sendLabel,
    this.leading = const <Widget>[],
    this.trailing = const <Widget>[],
    this.hasAttachment = false,
    this.focusNode,
    this.onChanged,
    this.platform,
    super.key,
  });

  final TextEditingController controller;

  /// Called with the trimmed text when Send or the keyboard's send key fires
  /// with text or an attachment waiting.
  final ValueChanged<String> onSend;
  final String hint;
  final AppComposerVariant variant;
  final AppComposerState state;

  /// The hint while [state] is disabled; [hint] when null.
  final String? disabledHint;

  /// Shown in place of the field while [state] is sent.
  final String? sentLabel;

  /// Send's accessible name; the app's "Send" when null.
  final String? sendLabel;

  /// Before the field: [AppComposerAction]s or an [AppComposerAvatar].
  final List<Widget> leading;

  /// Between the field and Send.
  final List<Widget> trailing;

  /// Photos are waiting to be sent: Send shows without text.
  final bool hasAttachment;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final AppPlatform? platform;

  static const double _ringWidth = 2;

  @override
  State<AppComposer> createState() => _AppComposerState();
}

class _AppComposerState extends State<AppComposer> {
  bool _focused = false;

  bool get _canSend =>
      widget.controller.text.trim().isNotEmpty || widget.hasAttachment;

  void _send() {
    final open =
        widget.state == AppComposerState.empty ||
        widget.state == AppComposerState.typing;
    if (_canSend && open) widget.onSend(widget.controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final media = widget.variant == AppComposerVariant.onMedia;
    final disabled = widget.state == AppComposerState.disabled;
    final sending = widget.state == AppComposerState.sending;
    final sent = widget.state == AppComposerState.sent;
    final text = media ? colors.textOnMedia : colors.textPrimary;
    final soft = media ? colors.textOnMediaSoft : colors.textSecondary;
    final pill = BorderRadius.circular(context.appRadii.full);
    return _ComposerScope(
      media: media,
      disabled: disabled || sent,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: FloatingGlass(
          media: media,
          platform: widget.platform,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: pill,
              border: _focused && !disabled
                  ? Border.all(
                      color: media ? colors.textOnMedia : colors.focusRing,
                      width: AppComposer._ringWidth,
                    )
                  : null,
            ),
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final showSend = !sent && !disabled && (_canSend || sending);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    if (widget.leading.isEmpty)
                      const SizedBox(width: AppSpaceTokens.s8)
                    else
                      for (final item in widget.leading) _Slot(child: item),
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppLayoutTokens.composerHeight,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpaceTokens.s8,
                            vertical: AppSpaceTokens.s14,
                          ),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            heightFactor: 1,
                            child: sent
                                ? Text(
                                    widget.sentLabel ?? '',
                                    style: type.body.copyWith(color: soft),
                                  )
                                : TextField(
                                    controller: widget.controller,
                                    focusNode: widget.focusNode,
                                    enabled: !disabled,
                                    onChanged: widget.onChanged,
                                    minLines: 1,
                                    maxLines: AppLayoutTokens.composerMaxLines,
                                    textInputAction: TextInputAction.send,
                                    onSubmitted: (_) => _send(),
                                    style: type.body.copyWith(color: text),
                                    cursorColor: media
                                        ? colors.textOnMedia
                                        : colors.accentDefault,
                                    decoration: InputDecoration(
                                      isCollapsed: true,
                                      border: InputBorder.none,
                                      hintText: disabled
                                          ? (widget.disabledHint ?? widget.hint)
                                          : widget.hint,
                                      hintStyle: type.body.copyWith(
                                        color: soft,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                    for (final item in widget.trailing) _Slot(child: item),
                    if (showSend)
                      _Slot(
                        child: AppTapArea(
                          onPressed: sending ? null : _send,
                          radius: pill,
                          semanticLabel:
                              widget.sendLabel ?? context.l10n.sendToSend,
                          builder: (context, s) => SizedBox.square(
                            dimension: AppLayoutTokens.touchTarget,
                            child: Center(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.accentDefault,
                                  shape: BoxShape.circle,
                                ),
                                child: SizedBox.square(
                                  dimension: AppLayoutTokens.controlHeightSm,
                                  child: Center(
                                    child: sending
                                        ? SizedBox.square(
                                            dimension: AppIconTokens.sm,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: colors.textOnAccent,
                                            ),
                                          )
                                        : Icon(
                                            AppIcons.arrowUp,
                                            size: AppIconTokens.md,
                                            color: colors.textOnAccent,
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: AppSpaceTokens.s8),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A leading or trailing cell: one touch target tall, bottom-aligned with the
/// first line so the field can grow above it.
class _Slot extends StatelessWidget {
  const _Slot({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: AppLayoutTokens.composerHeight,
    child: Center(child: child),
  );
}

class _ComposerScope extends InheritedWidget {
  const _ComposerScope({
    required this.media,
    required this.disabled,
    required super.child,
  });

  final bool media;
  final bool disabled;

  static _ComposerScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ComposerScope>();

  @override
  bool updateShouldNotify(_ComposerScope old) =>
      old.media != media || old.disabled != disabled;
}

/// AppComposerAction — a 48 dp button in the composer's leading or trailing
/// slot (camera, library, heart): a tinted disc on the page, a bare glyph
/// over media.
class AppComposerAction extends StatelessWidget {
  const AppComposerAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scope = _ComposerScope.of(context);
    final media = scope?.media ?? false;
    return AppTapArea(
      onPressed: scope?.disabled ?? false ? null : onPressed,
      radius: BorderRadius.circular(context.appRadii.full),
      semanticLabel: label,
      builder: (context, s) => SizedBox.square(
        dimension: AppLayoutTokens.touchTarget,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: media ? null : colors.accentTint,
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(
              dimension: AppLayoutTokens.controlHeightSm,
              child: Icon(
                icon,
                size: AppIconTokens.sm,
                color: media ? colors.textOnMedia : colors.accentPressed,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// AppComposerAvatar — the viewer's avatar at the start of a comment
/// composer.
class AppComposerAvatar extends StatelessWidget {
  const AppComposerAvatar({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final media = _ComposerScope.of(context)?.media ?? false;
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: AppSpaceTokens.s8,
        end: AppSpaceTokens.s4,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: media
              ? colors.textOnMedia.withValues(alpha: 0.16)
              : colors.bgRaised,
          shape: BoxShape.circle,
          border: Border.all(
            color: media ? colors.glassRim : colors.lineHairline,
          ),
        ),
        child: SizedBox.square(
          dimension: AvatarSize.s32.dimension,
          child: Icon(
            AppIcons.user,
            size: AppIconTokens.sm,
            color: media ? colors.textOnMedia : colors.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// AppComposerReplyChip — the "Replying to" line above a composer: a glass
/// chip with the label, an optional [detail] line (the quoted message) and a
/// cancel button, drawn on the composer's variant.
class AppComposerReplyChip extends StatelessWidget {
  const AppComposerReplyChip({
    required this.label,
    required this.cancelLabel,
    required this.onCancel,
    this.detail,
    this.variant = AppComposerVariant.surface,
    super.key,
  });

  final String label;
  final String cancelLabel;
  final VoidCallback onCancel;

  /// A second line under [label], such as the message being answered.
  final String? detail;
  final AppComposerVariant variant;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final media = variant == AppComposerVariant.onMedia;
    final soft = media ? colors.textOnMediaSoft : colors.textSecondary;
    final ink = media ? colors.textOnMedia : colors.textPrimary;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: FloatingGlass(
        media: media,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(
            start: AppSpaceTokens.s16,
            end: AppSpaceTokens.s4,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppSpaceTokens.s8,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.caption.copyWith(
                          color: detail == null ? soft : ink,
                          fontWeight: detail == null ? null : FontWeight.w600,
                        ),
                      ),
                      if (detail case final detail?)
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.caption.copyWith(color: soft),
                        ),
                    ],
                  ),
                ),
              ),
              AppIconButton(
                icon: AppIcons.close,
                plain: true,
                size: AppIconButtonSize.s,
                semanticLabel: cancelLabel,
                onPressed: onCancel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// AppComposerStrip — a rounded glass card in the composer's bar, over the
/// pill: photos waiting to go, the look attached to the next message, a
/// restricted notice. It floats with the composer (same bar, same width), so
/// the thread shows through and around it and nothing docks to the screen.
class AppComposerStrip extends StatelessWidget {
  const AppComposerStrip({
    required this.child,
    this.variant = AppComposerVariant.surface,
    this.padding = const EdgeInsets.all(AppLayoutTokens.itemGap),
    super.key,
  });

  final Widget child;
  final AppComposerVariant variant;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => FloatingGlass(
    media: variant == AppComposerVariant.onMedia,
    radius: BorderRadius.circular(context.appRadii.xl),
    child: Padding(padding: padding, child: child),
  );
}

/// AppComposerPhotos — the photos waiting to be sent, as a strip of 60 px
/// thumbnails each with a remove button, on an [AppComposerStrip].
class AppComposerPhotos extends StatelessWidget {
  const AppComposerPhotos({
    required this.images,
    required this.removeLabel,
    required this.onRemove,
    super.key,
  });

  final List<ImageProvider<Object>> images;
  final String removeLabel;
  final ValueChanged<int> onRemove;

  static const double _thumb = 60;

  @override
  Widget build(BuildContext context) => AppComposerStrip(
    padding: EdgeInsets.zero,
    child: SizedBox(
      height: _thumb + 2 * AppLayoutTokens.itemGap,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(AppLayoutTokens.itemGap),
        itemCount: images.length,
        separatorBuilder: (_, _) =>
            const SizedBox(width: AppLayoutTokens.itemGap),
        itemBuilder: (context, i) => Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            AppPhoto(
              image: images[i],
              width: _thumb,
              height: _thumb,
              radius: context.appRadii.md,
            ),
            PositionedDirectional(
              top: -AppSpaceTokens.s6,
              end: -AppSpaceTokens.s6,
              child: AppIconButton(
                icon: AppIcons.close,
                size: AppIconButtonSize.s,
                semanticLabel: removeLabel,
                onPressed: () => onRemove(i),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// AppComposerReactions — the quick reaction emoji above a comment composer,
/// on a glass pill of the composer's variant.
class AppComposerReactions extends StatelessWidget {
  const AppComposerReactions({
    required this.reactions,
    required this.onReact,
    this.variant = AppComposerVariant.surface,
    super.key,
  });

  final List<String> reactions;
  final ValueChanged<String> onReact;
  final AppComposerVariant variant;

  @override
  Widget build(BuildContext context) => Align(
    child: FloatingGlass(
      media: variant == AppComposerVariant.onMedia,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s8),
        child: QuickReactions(
          reactions: reactions,
          emojiSize: 20,
          packed: true,
          onReact: onReact,
        ),
      ),
    ),
  );
}
