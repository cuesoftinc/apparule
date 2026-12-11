import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// DurationChip — the Figma `Duration Chip` (277:1047): a 26 px glass pill
/// with a clip length such as `0:24`.
class DurationChip extends StatelessWidget {
  const DurationChip({required this.duration, super.key});

  final Duration duration;

  /// `m:ss` for a clip length.
  static String format(Duration duration) {
    final seconds = duration.inSeconds;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '${seconds ~/ 60}:$s';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.glassPill,
        borderRadius: BorderRadius.circular(context.appRadii.full),
        border: Border.all(color: colors.glassRim),
      ),
      child: Text(
        format(duration),
        style: context.appType.label.copyWith(color: colors.textOnMedia),
      ),
    );
  }
}
