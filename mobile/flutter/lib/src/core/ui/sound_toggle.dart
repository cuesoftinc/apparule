import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:material_ui/material_ui.dart';

/// SoundToggle — the Figma `Sound Toggle` set (277:1105): the media icon
/// button with the speaker glyph. [muted] draws the crossed speaker.
/// `onPressed == null` is Disabled.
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
  Widget build(BuildContext context) => AppIconButton(
    icon: muted ? AppIcons.volumeOff : AppIcons.volumeOn,
    onPressed: onPressed,
    semanticLabel: muted
        ? (mutedLabel ?? context.l10n.reelsSoundOff)
        : (unmutedLabel ?? context.l10n.reelsSoundOn),
    size: AppIconButtonSize.xs,
    style: AppIconButtonStyle.media,
  );
}
