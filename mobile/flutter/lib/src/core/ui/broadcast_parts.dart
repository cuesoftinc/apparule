import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// BroadcastControlBar — the Figma `Broadcast Control Bar` (282:1844): the
/// host's microphone and camera toggles, the flip control and End. The
/// toggles show their off state crossed out; End is the destructive item.
class BroadcastControlBar extends StatelessWidget {
  const BroadcastControlBar({
    required this.microphoneOn,
    required this.cameraOn,
    required this.onMicrophone,
    required this.onCamera,
    required this.onEnd,
    this.endLabel = 'End',
    super.key,
  });

  final bool microphoneOn;
  final bool cameraOn;
  final VoidCallback? onMicrophone;
  final VoidCallback? onCamera;
  final VoidCallback? onEnd;
  final String endLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    Widget toggle({
      required IconData icon,
      required bool on,
      required String label,
      required VoidCallback? tap,
    }) => AppTapArea(
      onPressed: tap,
      radius: BorderRadius.circular(context.appRadii.full),
      semanticLabel: label,
      selected: on,
      builder: (context, state) => SizedBox.square(
        dimension: 56,
        child: Center(
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: on ? colors.glassPill : colors.textOnMedia,
              shape: BoxShape.circle,
              border: Border.all(color: colors.glassRim),
            ),
            child: Icon(
              icon,
              size: 22,
              color: on ? colors.textOnMedia : const Color(0xFF1E2433),
            ),
          ),
        ),
      ),
    );
    return SizedBox(
      height: 64,
      child: Row(
        children: <Widget>[
          toggle(
            icon: microphoneOn ? AppIcons.mic : AppIcons.micOff,
            on: microphoneOn,
            label: microphoneOn ? 'Mute microphone' : 'Unmute microphone',
            tap: onMicrophone,
          ),
          toggle(
            icon: cameraOn ? AppIcons.video : AppIcons.close,
            on: cameraOn,
            label: cameraOn ? 'Turn camera off' : 'Turn camera on',
            tap: onCamera,
          ),
          const Spacer(),
          Button(
            label: endLabel,
            onPressed: onEnd,
            kind: ButtonKind.destructive,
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
              Icon(AppIcons.circleCheck, size: 16, color: colors.textOnMedia),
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
