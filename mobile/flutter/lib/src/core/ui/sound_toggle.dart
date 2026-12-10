import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// SoundToggle — the Figma `Sound Toggle` set (277:1105): a 44 px target
/// holding a 32 px media pill with the speaker glyph. [muted] draws the
/// crossed speaker. `onPressed == null` is Disabled.
class SoundToggle extends StatelessWidget {
  const SoundToggle({
    required this.muted,
    required this.onPressed,
    this.mutedLabel,
    this.unmutedLabel,
    super.key,
  });

  final bool muted;
  final VoidCallback? onPressed;
  final String? mutedLabel;
  final String? unmutedLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.full);
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: muted
          ? (mutedLabel ?? context.l10n.reelsSoundOff)
          : (unmutedLabel ?? context.l10n.reelsSoundOn),
      hoverColor: colors.overlayHover,
      builder: (context, state) => SizedBox.square(
        dimension: 44,
        child: Center(
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: colors.mediaPill,
              shape: BoxShape.circle,
            ),
            child: Icon(
              muted ? AppIcons.volumeOff : AppIcons.volumeOn,
              size: 16,
              color: colors.textOnMedia,
            ),
          ),
        ),
      ),
    );
  }
}
