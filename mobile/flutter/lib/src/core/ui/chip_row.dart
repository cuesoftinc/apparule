import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/recipient_chip.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Chip Row` Kind axis (700:4446).
enum ChipRowKind { filter, recipient, short }

/// ChipRow — the Figma `Chip Row` (700:4446): chips on one scrolling line.
/// Filter is single or multi select [AppChip]s (Discover, Inbox), Recipient
/// the removable person chips of New Message, Short the compact row used in
/// the ad interests. All chips are 44 px targets with the shared states.
class ChipRow extends StatelessWidget {
  const ChipRow.filter({
    required this.labels,
    required this.selected,
    required ValueChanged<int> onToggle,
    this.platform,
    super.key,
  }) : kind = ChipRowKind.filter,
       onTap = onToggle,
       people = const <(String, ImageProvider<Object>?)>[];

  const ChipRow.recipient({
    required this.people,
    required ValueChanged<int> onRemove,
    super.key,
  }) : kind = ChipRowKind.recipient,
       platform = null,
       labels = const <String>[],
       selected = const <int>{},
       onTap = onRemove;

  const ChipRow.short({
    required this.labels,
    required this.selected,
    required ValueChanged<int> onToggle,
    this.platform,
    super.key,
  }) : kind = ChipRowKind.short,
       onTap = onToggle,
       people = const <(String, ImageProvider<Object>?)>[];

  final ChipRowKind kind;
  final AppPlatform? platform;
  final List<String> labels;
  final Set<int> selected;
  final List<(String, ImageProvider<Object>?)> people;

  /// Toggle (filter, short) or remove (recipient) by index.
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      if (kind == ChipRowKind.recipient)
        for (var i = 0; i < people.length; i++)
          RecipientChip(
            name: people[i].$1,
            image: people[i].$2,
            onRemove: () => onTap(i),
          )
      else
        for (var i = 0; i < labels.length; i++)
          AppChip(
            label: labels[i],
            selected: selected.contains(i),
            platform: platform,
            onPressed: () => onTap(i),
          ),
    ];
    return SizedBox(
      height: AppLayoutTokens.touchTarget,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AppLayoutTokens.pageMargin,
        ),
        itemCount: children.length,
        separatorBuilder: (_, _) => SizedBox(
          width: kind == ChipRowKind.short
              ? AppSpaceTokens.s8
              : AppSpaceTokens.s10,
        ),
        itemBuilder: (_, i) => Center(child: children[i]),
      ),
    );
  }
}
