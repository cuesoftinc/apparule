import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:apparule/src/features/profile/presentation/body_choice_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Which Body Should We Show? The Measure portrait's question for an account
/// that never chose its body: Woman or Man, in the Settings body rows, since
/// the portrait's clothing follows the body and is never guessed. The chosen
/// body, or null when the sheet is closed unanswered.
Future<BodyChoice?> showPortraitBodyChoiceSheet(BuildContext context) =>
    Sheet.show<BodyChoice>(
      context,
      title: context.l10n.measurePortraitBodyChoiceTitle,
      child: const PortraitBodyChoiceBody(),
    );

/// The sheet's body: the line, the Woman and Man rows and Continue, which
/// waits for a row.
class PortraitBodyChoiceBody extends StatefulWidget {
  const PortraitBodyChoiceBody({super.key});

  /// The rows the portrait asks between; the Unisex body is Settings' own.
  static const List<BodyChoice> choices = <BodyChoice>[
    BodyChoice.women,
    BodyChoice.men,
  ];

  @override
  State<PortraitBodyChoiceBody> createState() => _PortraitBodyChoiceBodyState();
}

class _PortraitBodyChoiceBodyState extends State<PortraitBodyChoiceBody> {
  BodyChoice? _choice;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final choice = _choice;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          l10n.measurePortraitBodyChoiceBody,
          textAlign: TextAlign.center,
          style: type.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        BodyChoicePicker(
          selected: choice,
          choices: PortraitBodyChoiceBody.choices,
          onChanged: (value) => setState(() => _choice = value),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: l10n.bodyChoiceContinue,
          expand: true,
          onPressed: choice == null
              ? null
              : () => Navigator.of(context).pop(choice),
        ),
      ],
    );
  }
}
