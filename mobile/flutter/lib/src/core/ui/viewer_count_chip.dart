import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:material_ui/material_ui.dart';

/// ViewerCountChip — the Figma `Viewer Count Chip` (282:1539): a small media
/// pill with an eye and the watching count, such as `1.2k`. The count arrives
/// formatted and always reads at least the live count.
class ViewerCountChip extends StatelessWidget {
  const ViewerCountChip({required this.count, super.key});

  final String count;

  @override
  Widget build(BuildContext context) => Semantics(
    label: context.l10n.uiBWatching(count),
    excludeSemantics: true,
    child: AppMediaPill(
      label: count,
      icon: AppIcons.eye,
      size: AppPillSize.sm,
      tone: AppPillTone.scrim,
    ),
  );
}
