import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `RSVP Control` axis (282:1886).
enum Rsvp { notGoing, interested, going }

/// RsvpControl — the Figma `RSVP Control` (282:1886): Interested and
/// Going as two pills; the chosen one fills and swaps its label in 150 ms
/// (SI-5), choosing it again returns to Not Going.
class RsvpControl extends StatelessWidget {
  const RsvpControl({
    required this.value,
    required this.onChanged,
    this.interestedLabel = 'Interested',
    this.goingLabel = 'Going',
    super.key,
  });

  final Rsvp value;
  final ValueChanged<Rsvp> onChanged;
  final String interestedLabel;
  final String goingLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final duration = context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 150);
    Widget pill(Rsvp target, String label, IconData icon) {
      final on = value == target;
      return Expanded(
        child: AppTapArea(
          onPressed: () => onChanged(on ? Rsvp.notGoing : target),
          radius: BorderRadius.circular(context.appRadii.full),
          semanticLabel: label,
          selected: on,
          builder: (context, state) => AnimatedContainer(
            duration: duration,
            height: 44,
            decoration: BoxDecoration(
              color: on ? colors.accentDefault : null,
              borderRadius: BorderRadius.circular(context.appRadii.full),
              border: Border.all(
                color: on ? colors.accentDefault : colors.lineStrong,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  on ? AppIcons.check : icon,
                  size: 18,
                  color: on ? colors.textOnAccent : colors.textPrimary,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: context.appType.button.copyWith(
                    color: on ? colors.textOnAccent : colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: <Widget>[
        pill(Rsvp.interested, interestedLabel, AppIcons.sparkles),
        const SizedBox(width: 8),
        pill(Rsvp.going, goingLabel, AppIcons.circleCheck),
      ],
    );
  }
}
