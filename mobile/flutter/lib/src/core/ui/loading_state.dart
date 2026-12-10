import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Loading State` Tone axis (685:4343).
enum LoadingTone { defaultTone, onMedia }

/// LoadingState — the Figma `Loading State` set (685:4343): a spinner and
/// an optional label. On Media draws white over a dark picture. Screens
/// prefer a skeleton that mirrors the loaded layout; this is for waits
/// with no layout, such as posting or reconnecting.
class LoadingState extends StatelessWidget {
  const LoadingState({
    this.label,
    this.tone = LoadingTone.defaultTone,
    super.key,
  });

  final String? label;
  final LoadingTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final ink = tone == LoadingTone.onMedia
        ? colors.textOnMedia
        : colors.accentDefault;
    return Semantics(
      liveRegion: true,
      label: label ?? context.l10n.uiALoading,
      excludeSemantics: true,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox.square(
              dimension: 40,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: ink,
                backgroundColor: tone == LoadingTone.onMedia
                    ? null
                    : colors.lineHairline,
              ),
            ),
            if (label != null) ...<Widget>[
              const SizedBox(height: AppSpaceTokens.s12),
              Text(
                label!,
                style: context.appType.body.copyWith(
                  color: tone == LoadingTone.onMedia
                      ? colors.textOnMediaSoft
                      : colors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
