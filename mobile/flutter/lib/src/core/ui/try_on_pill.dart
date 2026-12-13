import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:material_ui/material_ui.dart';

/// TryOnPill — the Try On pill over a Reel, beside the look tag: a media
/// pill with a Try On glyph and the label. Shown only where the post's 3D
/// garment is ready.
class TryOnPill extends StatelessWidget {
  const TryOnPill({required this.label, required this.onPressed, super.key});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => AppMediaPill(
    label: label,
    icon: AppIcons.tryOn,
    size: AppPillSize.lg,
    onPressed: onPressed,
  );
}
