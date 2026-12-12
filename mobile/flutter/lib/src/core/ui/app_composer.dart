import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/theme/tokens/type_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/floating_composer_host.dart';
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

/// Where the composer sits: docked on a page, docked on a dark sheet
/// ([onImmersive], the reels comments), or floating as dark glass over photos
/// and video (stories, live).
enum AppComposerVariant {
  surface,
  onMedia,
  onImmersive;

  /// Light ink on a dark ground.
  bool get lightInk => this != surface;

  /// Floating glass over media; the others are flat on their footer.
  bool get glass => this == onMedia;
}

/// AppComposer — the one composer every message, comment and reply bar
/// draws, as Instagram's: a large field-grey pill (flat, on a docked footer;
/// glass only over media) at least
/// [AppLayoutTokens.composerHeight] tall that grows to [AppLayoutTokens
/// .composerMaxLines] lines, with the [leading] slot (a chat's solid camera
/// disc), the field, the [trailing] actions (plain 24 glyphs: photos, a heart)
/// and a Send that shows once there is text or an attachment: an accent disc,
/// or the word [sendText] ("Post") in a comment, whose [outside] slot holds the
/// viewer's avatar. Place it in a `DockedFooterHost` (or
/// `AppScreen.bottomBar`) so it floats above the keyboard and the bottom edge
/// with the list's last item clear of it.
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
    this.outside = const <Widget>[],
    this.sendText,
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

  /// Left of the pill, outside it: the viewer's avatar of a comment.
  final List<Widget> outside;

  /// Send as this word in the accent colour ("Post") instead of the disc.
  final String? sendText;

  /// Photos are waiting to be sent: Send shows without text.
  final bool hasAttachment;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final AppPlatform? platform;

  static const double _ringWidth = 2;

  /// The camera disc and the Send disc.
  static const double discSize = 36;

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
    final media = widget.variant.lightInk;
    final disabled = widget.state == AppComposerState.disabled;
    final sending = widget.state == AppComposerState.sending;
    final sent = widget.state == AppComposerState.sent;
    final text = media ? colors.textOnMedia : colors.textPrimary;
    final soft = media ? colors.textOnMediaSoft : colors.textSecondary;
    final pill = BorderRadius.circular(context.appRadii.full);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _ComposerScope(
      media: media,
      disabled: disabled || sent,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            for (final item in widget.outside)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: AppSpaceTokens.s12,
                  bottom: AppSpaceTokens.s6,
                ),
                child: item,
              ),
            Expanded(
              child: _ComposerSurface(
                variant: widget.variant,
                platform: widget.platform,
                fill: dark ? colors.bgRaised : colors.bgGround,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: pill,
                    border: _focused && !disabled
                        ? Border.all(
                            color: media
                                ? colors.textOnMedia
                                : colors.focusRing,
                            width: AppComposer._ringWidth,
                          )
                        : null,
                  ),
                  child: ListenableBuilder(
                    listenable: widget.controller,
                    builder: (context, _) {
                      final showSend =
                          !sent && !disabled && (_canSend || sending);
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          if (widget.leading.isEmpty)
                            const SizedBox(width: AppSpaceTokens.s12)
                          else
                            for (final item in widget.leading)
                              _Slot(child: item),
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
                                          style: AppTypeTokens.bodyLg.copyWith(
                                            color: soft,
                                          ),
                                        )
                                      : TextField(
                                          controller: widget.controller,
                                          focusNode: widget.focusNode,
                                          enabled: !disabled,
                                          onChanged: widget.onChanged,
                                          minLines: 1,
                                          maxLines:
                                              AppLayoutTokens.composerMaxLines,
                                          textInputAction: TextInputAction.send,
                                          onSubmitted: (_) => _send(),
                                          style: AppTypeTokens.bodyLg.copyWith(
                                            color: text,
                                          ),
                                          cursorColor: media
                                              ? colors.textOnMedia
                                              : colors.accentDefault,
                                          decoration: InputDecoration(
                                            isCollapsed: true,
                                            border: InputBorder.none,
                                            hintText: disabled
                                                ? (widget.disabledHint ??
                                                      widget.hint)
                                                : widget.hint,
                                            hintStyle: AppTypeTokens.bodyLg
                                                .copyWith(color: soft),
                                          ),
                                        ),
                                ),
                              ),
                            ),
                          ),
                          for (final item in widget.trailing)
                            _Slot(child: item),
                          if (showSend)
                            _Slot(child: _sendButton(context, pill, sending))
                          else
                            const SizedBox(width: AppSpaceTokens.s8),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Send: the word [AppComposer.sendText] in the accent colour, or an accent
  /// disc with an up arrow, drawn at the camera disc's size.
  Widget _sendButton(BuildContext context, BorderRadius pill, bool sending) {
    final colors = context.appColors;
    final label = widget.sendLabel ?? context.l10n.sendToSend;
    final word = widget.sendText;
    return AppTapArea(
      onPressed: sending ? null : _send,
      radius: pill,
      semanticLabel: label,
      builder: (context, s) {
        if (word != null && !sending) {
          return Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s16,
              vertical: AppSpaceTokens.s12,
            ),
            child: Text(
              word,
              style: context.appType.button.copyWith(
                color: colors.accentDefault,
              ),
            ),
          );
        }
        return SizedBox.square(
          dimension: AppLayoutTokens.touchTarget,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.accentDefault,
                shape: BoxShape.circle,
              ),
              child: SizedBox.square(
                dimension: AppComposer.discSize,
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
                          size: AppIconTokens.sm,
                          color: colors.textOnAccent,
                        ),
                ),
              ),
            ),
          ),
        );
      },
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

/// How an [AppComposerAction] draws: a plain glyph (photos, mic, plus) or a
/// solid accent disc (the chat's camera).
enum AppComposerActionStyle { glyph, disc }

/// AppComposerAction — a button in the composer's leading or trailing slot:
/// by default a plain 24 glyph on a 48 target (Instagram's mic, photo and
/// plus), or with [AppComposerActionStyle.disc] the solid 36 accent disc with
/// a white glyph (its camera).
class AppComposerAction extends StatelessWidget {
  const AppComposerAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.style = AppComposerActionStyle.glyph,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final AppComposerActionStyle style;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scope = _ComposerScope.of(context);
    final media = scope?.media ?? false;
    final disc = style == AppComposerActionStyle.disc;
    return AppTapArea(
      onPressed: scope?.disabled ?? false ? null : onPressed,
      radius: BorderRadius.circular(context.appRadii.full),
      semanticLabel: label,
      builder: (context, s) => SizedBox(
        width: AppLayoutTokens.touchTarget,
        height: AppLayoutTokens.touchTarget,
        child: Center(
          child: disc
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    color: media
                        ? colors.textOnMedia.withValues(alpha: 0.2)
                        : colors.accentDefault,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox.square(
                    dimension: AppComposer.discSize,
                    child: Icon(
                      icon,
                      size: AppIconTokens.sm,
                      color: media ? colors.textOnMedia : colors.textOnAccent,
                    ),
                  ),
                )
              : Icon(
                  icon,
                  size: AppIconTokens.md,
                  color: media ? colors.textOnMedia : colors.textPrimary,
                ),
        ),
      ),
    );
  }
}

/// AppComposerAvatar — the viewer's avatar left of a comment composer, 40
/// across: their photo, or the silhouette when none is known.
class AppComposerAvatar extends StatelessWidget {
  const AppComposerAvatar({this.image, this.name, super.key});

  final ImageProvider<Object>? image;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final media = _ComposerScope.of(context)?.media ?? false;
    final photo = image;
    return DecoratedBox(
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
        dimension: AppSpaceTokens.s40,
        child: photo != null
            ? ClipOval(
                child: Image(image: photo, fit: BoxFit.cover),
              )
            : Icon(
                AppIcons.user,
                size: AppIconTokens.md,
                color: media ? colors.textOnMedia : colors.textSecondary,
              ),
      ),
    );
  }
}

/// AppComposerReplyChip — the "Replying to" line above a composer: a flat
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
    final media = variant.lightInk;
    final soft = media ? colors.textOnMediaSoft : colors.textSecondary;
    final ink = media ? colors.textOnMedia : colors.textPrimary;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: _ComposerSurface(
        variant: variant,
        fill: colors.bgRaised,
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

/// AppComposerStrip — a rounded card in the composer's footer, over the pill:
/// photos waiting to go, the look attached to the next message, a restricted
/// notice. It is part of the docked footer (same width), flat on it.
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
  Widget build(BuildContext context) => _ComposerSurface(
    variant: variant,
    fill: context.appColors.bgRaised,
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

/// AppComposerReactions — the quick reaction emoji above a comment composer
/// (Instagram's row of seven or eight, spread across the full width), flat on
/// the docked footer.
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s8),
    child: QuickReactions(
      reactions: reactions,
      emojiSize: 26,
      onReact: onReact,
    ),
  );
}

/// The surface behind a composer pill, strip or chip: floating dark glass over
/// media ([AppComposerVariant.onMedia]); native Liquid Glass inside a
/// `FloatingComposerHost` (the iOS chat); flat on the docked footer everywhere
/// else, with nothing to blur behind it.
class _ComposerSurface extends StatelessWidget {
  const _ComposerSurface({
    required this.variant,
    required this.fill,
    required this.child,
    this.radius,
    this.platform,
  });

  final AppComposerVariant variant;
  final Color fill;
  final BorderRadius? radius;
  final AppPlatform? platform;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final shape = radius ?? BorderRadius.circular(context.appRadii.full);
    if (variant.glass) {
      return FloatingGlass(
        media: true,
        platform: platform,
        radius: radius,
        child: child,
      );
    }
    if (variant == AppComposerVariant.surface &&
        ComposerFloatScope.of(context)) {
      // iPhone Instagram's DM pill: native Liquid Glass over the thread.
      return FloatingGlass(
        native: true,
        platform: platform,
        radius: radius,
        child: child,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: variant.lightInk ? colors.mediaPill : fill,
        borderRadius: shape,
        border: variant.lightInk ? Border.all(color: colors.glassRim) : null,
      ),
      child: child,
    );
  }
}
