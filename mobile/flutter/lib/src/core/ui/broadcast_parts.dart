import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// BroadcastControlBar — the Figma `Broadcast Control Bar` (282:1844): the
/// host's flip, microphone and camera controls as bare icons, and End as a
/// glass button at the end. The toggles show their off state crossed out.
class BroadcastControlBar extends StatelessWidget {
  const BroadcastControlBar({
    required this.microphoneOn,
    required this.cameraOn,
    required this.onMicrophone,
    required this.onCamera,
    required this.onEnd,
    this.onFlip,
    this.endLabel,
    super.key,
  });

  final bool microphoneOn;
  final bool cameraOn;
  final VoidCallback? onMicrophone;
  final VoidCallback? onCamera;
  final VoidCallback? onEnd;

  /// Swaps the cameras; the control shows only when this is set.
  final VoidCallback? onFlip;
  final String? endLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    Widget icon({
      required IconData glyph,
      required String label,
      required VoidCallback? tap,
      bool on = true,
    }) => AppTapArea(
      onPressed: tap,
      radius: BorderRadius.circular(context.appRadii.full),
      semanticLabel: label,
      selected: on,
      builder: (context, state) => SizedBox.square(
        dimension: 48,
        child: Icon(glyph, size: AppIconTokens.md, color: colors.textOnMedia),
      ),
    );
    return SizedBox(
      height: 64,
      child: Row(
        children: <Widget>[
          if (onFlip != null)
            icon(
              glyph: AppIcons.flip,
              label: context.l10n.goLiveFlip,
              tap: onFlip,
            ),
          icon(
            glyph: microphoneOn ? AppIcons.mic : AppIcons.micOff,
            label: microphoneOn
                ? context.l10n.uiBMuteMic
                : context.l10n.uiBUnmuteMic,
            tap: onMicrophone,
            on: microphoneOn,
          ),
          icon(
            glyph: cameraOn ? AppIcons.video : AppIcons.videoOff,
            label: cameraOn
                ? context.l10n.uiBCameraOff
                : context.l10n.uiBCameraOn,
            tap: onCamera,
            on: cameraOn,
          ),
          const Spacer(),
          Button(
            label: endLabel ?? context.l10n.broadcastEnd,
            onPressed: onEnd,
            kind: ButtonKind.onMedia,
            size: ButtonSize.sm,
          ),
        ],
      ),
    );
  }
}

/// The Figma `Stream Status Banner` Kind axis (282:1865).
enum StreamStatusKind { connecting, reconnecting, ended }

/// StreamStatusBanner — the Figma `Stream Status Banner` (282:1865): a
/// 41 px strip over the stream for Connecting, Reconnecting (with a
/// spinner) and Ended.
class StreamStatusBanner extends StatelessWidget {
  const StreamStatusBanner({
    required this.kind,
    required this.label,
    super.key,
  });

  final StreamStatusKind kind;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final busy = kind != StreamStatusKind.ended;
    return Semantics(
      liveRegion: true,
      label: label,
      excludeSemantics: true,
      child: Container(
        height: 41,
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        decoration: BoxDecoration(
          color: colors.glassPill,
          borderRadius: BorderRadius.circular(context.appRadii.md),
          border: Border.all(color: colors.glassRim),
        ),
        child: Row(
          children: <Widget>[
            if (busy)
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.textOnMedia,
                ),
              )
            else
              Icon(
                AppIcons.circleCheck,
                size: AppIconTokens.small,
                color: colors.textOnMedia,
              ),
            const SizedBox(width: AppSpaceTokens.s8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.appType.label.copyWith(
                  color: colors.textOnMedia,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
