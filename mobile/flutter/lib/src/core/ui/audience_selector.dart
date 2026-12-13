import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Audience Selector` Selected axis (285:3469).
enum AdAudience { everyone, followers, interests }

/// AudienceSelector — the Figma `Audience Selector` (1148:5024): three
/// radio [AppChoiceRow]s (Everyone, Followers, Interests), each with a one
/// line description. Choosing Interests reveals the interest chips the Ads
/// area draws under it.
class AudienceSelector extends StatelessWidget {
  const AudienceSelector({
    required this.selected,
    required this.onChanged,
    required this.labels,
    required this.descriptions,
    super.key,
  });

  final AdAudience selected;
  final ValueChanged<AdAudience> onChanged;
  final Map<AdAudience, String> labels;
  final Map<AdAudience, String> descriptions;

  @override
  Widget build(BuildContext context) => Column(
    children: <Widget>[
      for (final audience in AdAudience.values)
        AppChoiceRow(
          title: labels[audience] ?? '',
          detail: descriptions[audience],
          selected: audience == selected,
          onChanged: (_) => onChanged(audience),
        ),
    ],
  );
}
