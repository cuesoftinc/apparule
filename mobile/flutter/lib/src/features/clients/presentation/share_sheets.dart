import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// Asks which Apparule account to ask for measurements (R5). Resolves to the
/// username typed, or null when closed.
Future<String?> showShareRequestSheet(
  BuildContext context, {
  required String clientName,
}) => Sheet.show<String>(
  context,
  title: context.l10n.clientShareAsk,
  child: _UsernameForm(
    body: context.l10n.clientShareDialogBody(clientName),
    label: context.l10n.clientShareUsername,
    action: context.l10n.clientShareSend,
  ),
);

class _UsernameForm extends StatefulWidget {
  const _UsernameForm({
    required this.body,
    required this.label,
    required this.action,
  });

  final String body;
  final String label;
  final String action;

  @override
  State<_UsernameForm> createState() => _UsernameFormState();
}

class _UsernameFormState extends State<_UsernameForm> {
  final TextEditingController _username = TextEditingController();

  @override
  void dispose() {
    _username.dispose();
    super.dispose();
  }

  String get _clean => _username.text.trim().replaceFirst('@', '');

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        Text(
          widget.body,
          style: context.appType.body.copyWith(color: colors.textSecondary),
        ),
        AppTextField(
          label: widget.label,
          controller: _username,
          hintText: context.l10n.sharingDesignerHint,
          textInputAction: TextInputAction.send,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            if (_clean.isNotEmpty) Navigator.of(context).pop(_clean);
          },
        ),
        Button(
          label: widget.action,
          expand: true,
          onPressed: _clean.isEmpty
              ? null
              : () => Navigator.of(context).pop(_clean),
        ),
      ],
    );
  }
}

/// Asks for the client's weight before a capture (R38): optional, in kg.
/// Resolves to a record with the weight (null when left blank), or null when
/// closed.
Future<({double? weightKg})?> showWeightSheet(
  BuildContext context, {
  required String clientName,
}) => Sheet.show<({double? weightKg})>(
  context,
  title: context.l10n.clientWeightTitle(clientName),
  child: const _WeightForm(),
);

class _WeightForm extends StatefulWidget {
  const _WeightForm();

  @override
  State<_WeightForm> createState() => _WeightFormState();
}

class _WeightFormState extends State<_WeightForm> {
  final TextEditingController _weight = TextEditingController();

  @override
  void dispose() {
    _weight.dispose();
    super.dispose();
  }

  double? get _kg {
    final n = double.tryParse(_weight.text.trim());
    if (n == null) return null;
    final rounded = (n * 10).round() / 10;
    return rounded >= 25 && rounded <= 300 ? rounded : null;
  }

  bool get _invalid => _weight.text.trim().isNotEmpty && _kg == null;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        AppTextField(
          label: l10n.clientWeightLabel,
          controller: _weight,
          unit: 'kg',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          helperText: l10n.clientWeightBody,
          errorText: _invalid ? l10n.clientWeightInvalid : null,
          onChanged: (_) => setState(() {}),
        ),
        Button(
          label: l10n.clientWeightContinue,
          expand: true,
          onPressed: _invalid
              ? null
              : () => Navigator.of(context).pop((weightKg: _kg)),
        ),
      ],
    );
  }
}
