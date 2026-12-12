import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The add and edit sheet of a client: name, phone or email, notes and the
/// measurement set their numbers are taken against. Resolves to the input, or
/// null when closed.
Future<ClientInput?> showClientFormSheet(
  BuildContext context, {
  required String title,
  required String actionLabel,
  Client? initial,
}) => Sheet.show<ClientInput>(
  context,
  title: title,
  child: _ClientForm(actionLabel: actionLabel, initial: initial),
);

class _ClientForm extends StatefulWidget {
  const _ClientForm({required this.actionLabel, this.initial});

  final String actionLabel;
  final Client? initial;

  @override
  State<_ClientForm> createState() => _ClientFormState();
}

class _ClientFormState extends State<_ClientForm> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initial?.name,
  );
  late final TextEditingController _contact = TextEditingController(
    text: widget.initial?.contact,
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.initial?.notes,
  );
  late MeasurementTemplate _template =
      widget.initial?.template ?? MeasurementTemplate.women;
  bool _attempted = false;

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    setState(() => _attempted = true);
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(
      ClientInput(
        name: name,
        contact: _contact.text.trim(),
        notes: _notes.text,
        template: _template,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s16,
        children: <Widget>[
          AppTextField(
            label: l10n.clientNameLabel,
            hintText: l10n.padRequestHintName,
            controller: _name,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            errorText: _attempted && _name.text.trim().isEmpty
                ? l10n.clientNameRequired
                : null,
            onChanged: (_) => setState(() {}),
          ),
          AppTextField(
            label: l10n.clientContactLabel,
            hintText: l10n.fieldHintPhoneOrEmail,
            controller: _contact,
            maxLength: 80,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
          ),
          AppTextField(
            label: l10n.clientNotesLabel,
            hintText: l10n.fieldHintClientNotes,
            controller: _notes,
            maxLines: 3,
            minLines: 3,
            maxLength: 2000,
            inputFormatters: <TextInputFormatter>[
              LengthLimitingTextInputFormatter(2000),
            ],
          ),
          AppSegmentedControl<MeasurementTemplate>(
            segments: <(MeasurementTemplate, String)>[
              (MeasurementTemplate.women, l10n.manualTemplateWomenShort),
              (MeasurementTemplate.men, l10n.manualTemplateMenShort),
            ],
            selected: _template,
            onChanged: (value) => setState(() => _template = value),
          ),
          Button(label: widget.actionLabel, expand: true, onPressed: _save),
        ],
      ),
    );
  }
}
