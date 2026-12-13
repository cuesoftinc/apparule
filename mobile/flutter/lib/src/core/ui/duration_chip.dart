import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:material_ui/material_ui.dart';

/// DurationChip — the Figma `Duration Chip` (277:1047): a small media pill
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
  Widget build(BuildContext context) =>
      AppMediaPill(label: format(duration), size: AppPillSize.sm);
}
