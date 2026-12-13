import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/camera_card.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Camera Chrome` Kind axis (277:2285).
enum CameraChromeKind { story, reel }

/// One side tool of the camera (Figma `Creator Tool`, 490:3012): a glyph
/// with its label under it, such as Flip, Flash, Timer, Text.
@immutable
class CreatorToolSpec {
  const CreatorToolSpec({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool active;
}

/// CreatorTool — the Figma `Creator Tool` and capture `Tool` parts: a 48 px
/// column holding a 44 px target with a 22 px glyph on the media, no disc.
class CreatorTool extends StatelessWidget {
  const CreatorTool({required this.spec, super.key});

  final CreatorToolSpec spec;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      width: 48,
      height: 48,
      child: AppTapArea(
        onPressed: spec.onPressed,
        radius: BorderRadius.circular(context.appRadii.full),
        semanticLabel: spec.label,
        selected: spec.active ? true : null,
        builder: (context, state) => SizedBox(
          width: 48,
          height: 48,
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox.square(
              dimension: 44,
              child: Center(
                child: Icon(
                  spec.icon,
                  size: 22,
                  color: spec.active
                      ? colors.accentDefault
                      : colors.textOnMedia,
                  shadows: <Shadow>[
                    Shadow(
                      color: colors.overlayShadow,
                      offset: const Offset(0, 1),
                      blurRadius: 3,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// CameraMode — the Figma `Mode Strip` (494:8477): a media pill of mode
/// labels (Story, Reel; Photo, Video) with the chosen one semibold over a
/// 4 px dot.
class CameraMode extends StatelessWidget {
  const CameraMode({
    required this.modes,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final List<String> modes;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final shadow = <Shadow>[
      Shadow(
        color: colors.overlayShadow,
        offset: const Offset(0, 1),
        blurRadius: 3,
      ),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.mediaPill,
        borderRadius: BorderRadius.circular(context.appRadii.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < modes.length; i++)
            AppTapArea(
              onPressed: () => onSelect(i),
              radius: BorderRadius.circular(context.appRadii.full),
              semanticLabel: modes[i],
              selected: i == selected,
              builder: (context, state) => ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s12,
                    0,
                    AppSpaceTokens.s12,
                    AppSpaceTokens.s4,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        modes[i],
                        style: (i == selected ? type.bodyStrong : type.body)
                            .copyWith(
                              color: colors.textOnMedia,
                              shadows: shadow,
                            ),
                      ),
                      if (i == selected) ...<Widget>[
                        const SizedBox(height: AppSpaceTokens.s2),
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            color: colors.textOnMedia,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// CameraChrome — the Figma `Camera Chrome` set (277:2285): everything
/// drawn over the live viewfinder for a Story (photo to 15 s) or a Reel
/// (to 20 s). Close top left (the shared on-media [AppHeader]), the elapsed
/// chip top centre, the tool stack under the close, the hint, then one row
/// on one centre line (the gallery tile left, the [shutter] slot centred,
/// the flip right) with the mode strip beneath it, as Instagram lays it out.
/// A tool with no `onPressed`, or the flip with no [onFlip], is not
/// drawn: a control that does nothing is left out. The viewfinder and its
/// scrims are behind it. The bottom controls sit [bottomInset] above the
/// screen edge (Figma 68 iOS, 131 Android).
class CameraChrome extends StatelessWidget {
  const CameraChrome({
    required this.kind,
    required this.shutter,
    required this.tools,
    required this.modes,
    required this.selectedMode,
    required this.onMode,
    required this.onClose,
    required this.onFlip,
    required this.onGallery,
    this.galleryImage,
    this.elapsedLabel,
    this.limitLabel,
    this.hint,
    this.topInset = 0,
    this.bottomInset = 68,
    this.window,
    super.key,
  });

  final CameraChromeKind kind;
  final Widget shutter;
  final List<CreatorToolSpec> tools;
  final List<String> modes;
  final int selectedMode;
  final ValueChanged<int> onMode;
  final VoidCallback onClose;
  final VoidCallback? onFlip;
  final VoidCallback? onGallery;
  final ImageProvider<Object>? galleryImage;

  /// `0:07` while recording.
  final String? elapsedLabel;

  /// The limit, `0:15` for a Story and `1:30` for a Reel.
  final String? limitLabel;

  /// The line in the pill over the mode strip.
  final String? hint;

  /// The status bar height the top row clears; the close sits 2 px under it.
  final double topInset;
  final double bottomInset;

  /// The window layout on a medium or expanded window: the controls stand
  /// around the [CameraWindowLayout.card] instead of over it.
  final CameraWindowLayout? window;

  Widget _close(BuildContext context) => AppCloseButton(
    onPressed: onClose,
    semanticLabel: context.l10n.storyCloseLabel,
  );

  Widget _elapsed(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s10),
      decoration: BoxDecoration(
        color: colors.glassPill,
        border: Border.all(color: colors.glassRim),
        borderRadius: BorderRadius.circular(context.appRadii.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s6,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: colors.accentDefault,
              shape: BoxShape.circle,
            ),
          ),
          Text(
            limitLabel == null ? elapsedLabel! : '$elapsedLabel / $limitLabel',
            style: type.label.copyWith(color: colors.textOnMedia),
          ),
        ],
      ),
    );
  }

  Widget _hint(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s14,
        vertical: AppSpaceTokens.s6,
      ),
      decoration: BoxDecoration(
        color: colors.mediaPill,
        borderRadius: BorderRadius.circular(context.appRadii.full),
      ),
      child: Text(
        hint!,
        textAlign: TextAlign.center,
        style: type.body.copyWith(
          color: colors.textOnMedia,
          shadows: <Shadow>[
            Shadow(
              color: colors.overlayShadow,
              offset: const Offset(0, 1),
              blurRadius: 3,
            ),
          ],
        ),
      ),
    );
  }

  Widget _modes() =>
      CameraMode(modes: modes, selected: selectedMode, onSelect: onMode);

  /// The last-photo tile Instagram puts bottom left: a rounded square, the
  /// picture when there is one, the image glyph otherwise.
  Widget _gallery(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.md);
    return SizedBox.square(
      dimension: 48,
      child: AppTapArea(
        onPressed: onGallery,
        radius: radius,
        semanticLabel: context.l10n.storyGalleryLabel,
        builder: (context, state) => Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: colors.glassPill,
            borderRadius: radius,
            border: Border.all(color: colors.textOnMedia, width: 1.5),
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: galleryImage == null
                ? Center(
                    child: Icon(
                      AppIcons.image,
                      size: AppIconTokens.md,
                      color: colors.textOnMedia,
                    ),
                  )
                : Image(
                    image: galleryImage!,
                    fit: BoxFit.cover,
                    width: 48,
                    height: 48,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _flip(BuildContext context) {
    final colors = context.appColors;
    return SizedBox.square(
      dimension: 48,
      child: AppTapArea(
        onPressed: onFlip,
        radius: BorderRadius.circular(context.appRadii.full),
        semanticLabel: context.l10n.goLiveFlip,
        builder: (context, state) => Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: colors.glassPill,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Icon(
              AppIcons.flip,
              size: AppIconTokens.md,
              color: colors.textOnMedia,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = window;
    if (layout != null) return _windowChrome(context, layout);
    return Stack(
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          top: topInset,
          child: AppHeader(
            style: AppHeaderStyle.onMedia,
            leading: _close(context),
          ),
        ),
        if (elapsedLabel != null)
          Positioned(
            left: 0,
            right: 0,
            top: topInset + 15,
            child: Center(child: _elapsed(context)),
          ),
        PositionedDirectional(
          start: AppLayoutTokens.topBarInset,
          top: topInset + AppLayoutTokens.topBarHeight + 2,
          child: Column(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              // A tool that does nothing is not drawn.
              for (final tool in tools)
                if (tool.onPressed != null) CreatorTool(spec: tool),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: bottomInset,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (hint != null) ...<Widget>[
                _hint(context),
                const SizedBox(height: 19),
              ],
              SizedBox(
                width: double.infinity,
                height: 72,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    shutter,
                    PositionedDirectional(start: 22, child: _gallery(context)),
                    if (onFlip != null)
                      PositionedDirectional(end: 22, child: _flip(context)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _modes(),
            ],
          ),
        ),
      ],
    );
  }

  /// The controls around the window's viewfinder card.
  Widget _windowChrome(BuildContext context, CameraWindowLayout layout) {
    final card = layout.card;
    final margin = layout.margin;
    final size = layout.window;
    // The glyphs, not their 44 and 48 targets, meet the page margin.
    final edge = margin - CameraWindowLayout.glyphInset;
    final end = margin - CameraWindowLayout.endInset;
    return Stack(
      children: <Widget>[
        PositionedDirectional(
          start: edge,
          top: layout.top,
          child: Column(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              _close(context),
              const SizedBox(height: AppSpaceTokens.s8),
              // A tool that does nothing is not drawn.
              for (final tool in tools)
                if (tool.onPressed != null) CreatorTool(spec: tool),
            ],
          ),
        ),
        if (elapsedLabel != null)
          PositionedDirectional(
            start: card.left,
            width: card.width,
            top: card.top + 12,
            child: Center(child: _elapsed(context)),
          ),
        if (hint != null)
          PositionedDirectional(
            start: card.left + AppSpaceTokens.s16,
            width: card.width - 2 * AppSpaceTokens.s16,
            bottom: size.height - card.bottom + AppSpaceTokens.s20,
            child: Center(child: _hint(context)),
          ),
        if (layout.landscape)
          PositionedDirectional(
            end: end,
            top: layout.top,
            bottom: layout.bottom,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: AppSpaceTokens.s20,
              children: <Widget>[
                _modes(),
                _gallery(context),
                shutter,
                if (onFlip != null) _flip(context),
              ],
            ),
          )
        else ...<Widget>[
          Positioned(
            left: 0,
            right: 0,
            bottom: layout.bottom + CameraWindowLayout.shutterRow + 12,
            child: Center(child: _modes()),
          ),
          PositionedDirectional(
            start: edge,
            end: end,
            bottom: layout.bottom,
            height: CameraWindowLayout.shutterRow,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                shutter,
                PositionedDirectional(start: 0, child: _gallery(context)),
                if (onFlip != null)
                  PositionedDirectional(end: 0, child: _flip(context)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
