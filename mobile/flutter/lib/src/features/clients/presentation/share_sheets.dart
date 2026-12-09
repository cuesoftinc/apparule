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
