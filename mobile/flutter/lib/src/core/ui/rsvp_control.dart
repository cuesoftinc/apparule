import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `RSVP Control` axis (282:1886).
enum Rsvp { notGoing, interested, going }

/// RsvpControl — the Figma `RSVP Control` (282:1886): Interested and
/// Going as two compact pills; the chosen one fills and swaps its label in
/// 150 ms (SI-5), choosing it again returns to Not Going.
class RsvpControl extends StatelessWidget {
  const RsvpControl({
    required this.value,
    required this.onChanged,
    this.interestedLabel,
    this.goingLabel,
    super.key,
  });

  final Rsvp value;
  final ValueChanged<Rsvp> onChanged;
  final String? interestedLabel;
  final String? goingLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final duration = context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 150);
    Widget pill(Rsvp target, String label) {
      final on = value == target;
      return AppTapArea(
        onPressed: () => onChanged(on ? Rsvp.notGoing : target),
        radius: BorderRadius.circular(context.appRadii.full),
        semanticLabel: label,
        selected: on,
        builder: (context, state) => ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          // As wide as the pill: a wrap's bounded width must not stretch it.
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: duration,
              height: 32,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              decoration: BoxDecoration(
                color: on ? colors.accentDefault : null,
                borderRadius: BorderRadius.circular(context.appRadii.full),
                border: Border.all(
                  color: on ? colors.accentDefault : colors.lineStrong,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (on) ...<Widget>[
                    Icon(
                      AppIcons.check,
                      size: AppIconTokens.tiny,
                      color: colors.textOnAccent,
                    ),
                    const SizedBox(width: AppSpaceTokens.s4),
                  ],
                  // Large text in a narrow pane: the label ends in an
                  // ellipsis inside the pill, never past it.
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.appType.label.copyWith(
                        color: on ? colors.textOnAccent : colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // The second pill moves under the first when large text leaves no
    // room for both on one line.
    return Wrap(
      spacing: AppSpaceTokens.s4,
      runSpacing: AppSpaceTokens.s4,
      children: <Widget>[
        pill(
          Rsvp.interested,
          interestedLabel ?? context.l10n.uiARsvpInterested,
        ),
        pill(Rsvp.going, goingLabel ?? context.l10n.uiARsvpGoing),
      ],
    );
  }
}
