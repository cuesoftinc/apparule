import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/media_action.dart';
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

/// CreatorTool — the Figma `Creator Tool`: a 44 px target, glyph on a
/// glass disc, a caption underneath.
class CreatorTool extends StatelessWidget {
  const CreatorTool({required this.spec, super.key});

  final CreatorToolSpec spec;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AppTapArea(
      onPressed: spec.onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: spec.label,
      selected: spec.active ? true : null,
      builder: (context, state) => SizedBox(
        width: 56,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: spec.active ? colors.accentDefault : colors.glassPill,
                shape: BoxShape.circle,
                border: Border.all(color: colors.glassRim),
              ),
              child: Icon(
                spec.icon,
                size: 20,
                color: spec.active ? colors.textOnAccent : colors.textOnMedia,
              ),
            ),
            const SizedBox(height: AppSpaceTokens.s2),
            Text(
              spec.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.appType.caption.copyWith(
                color: colors.textOnMedia,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// CameraMode — the Figma `Camera Mode` (494:3130): a row of mode labels
/// (Photo, Video; Story, Reel) with the chosen one in a white pill.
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var i = 0; i < modes.length; i++)
          AppTapArea(
            onPressed: () => onSelect(i),
            radius: BorderRadius.circular(context.appRadii.full),
            semanticLabel: modes[i],
            selected: i == selected,
            builder: (context, state) => Container(
              height: 44,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Container(
                height: 32,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: i == selected ? colors.textOnMedia : null,
                  borderRadius: BorderRadius.circular(context.appRadii.full),
                ),
                child: Text(
                  modes[i],
                  style: context.appType.label.copyWith(
                    color: i == selected
                        ? const Color(0xFF1E2433)
                        : colors.textOnMedia,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// CameraChrome — the Figma `Camera Chrome` set (277:2285): everything
/// drawn over the live viewfinder for a Story (photo to 15 s) or a Reel
/// (to 90 s). Close top left, the elapsed chip top centre, the side tools,
/// the mode row, the gallery thumb, the shutter ([shutter] slot, an
/// `AppShutterButton`) and a flip control. The viewfinder is behind it.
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

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        child: Stack(
          children: <Widget>[
            Align(
              alignment: Alignment.topLeft,
              child: MediaAction(
                kind: MediaActionKind.close,
                layout: MediaActionLayout.rail,
                onPressed: onClose,
                semanticLabel: 'Close',
              ),
            ),
            if (elapsedLabel != null)
              Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
                  child: IntrinsicWidth(
                    child: Container(
                      height: 26,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.stateLiveBadge,
                        borderRadius: BorderRadius.circular(
                          context.appRadii.full,
                        ),
                      ),
                      child: Text(
                        limitLabel == null
                            ? elapsedLabel!
                            : '$elapsedLabel / $limitLabel',
                        style: context.appType.count.copyWith(
                          color: colors.textOnMedia,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final tool in tools) ...<Widget>[
                      CreatorTool(spec: tool),
                      const SizedBox(height: AppSpaceTokens.s12),
                    ],
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      AppTapArea(
                        onPressed: onGallery,
                        radius: BorderRadius.circular(context.appRadii.md),
                        semanticLabel: 'Gallery',
                        builder: (context, state) => AppPhoto(
                          image: galleryImage,
                          width: 44,
                          height: 44,
                          radius: context.appRadii.md,
                        ),
                      ),
                      shutter,
                      AppTapArea(
                        onPressed: onFlip,
                        radius: BorderRadius.circular(context.appRadii.full),
                        semanticLabel: 'Flip camera',
                        builder: (context, state) => SizedBox.square(
                          dimension: 44,
                          child: Icon(
                            AppIcons.flip,
                            size: 24,
                            color: colors.textOnMedia,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpaceTokens.s8),
                  CameraMode(
                    modes: modes,
                    selected: selectedMode,
                    onSelect: onMode,
                  ),
                  const SizedBox(height: AppSpaceTokens.s8),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
