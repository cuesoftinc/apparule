import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// Whether a contact is an email address or a phone number with its country
/// code, the two the API can send a copy to.
enum CopyContact {
  email,
  phone;

  static CopyContact? of(String contact) {
    final text = contact.trim();
    if (RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)) return email;
    if (RegExp(r'^\+[\d\s().-]{8,18}$').hasMatch(text)) return phone;
    return null;
  }
}

/// Send Their Copy (R21): says where the copy goes and asks the designer to
/// confirm the client agreed. Resolves true once confirmed and sent.
Future<bool?> showSendCopySheet(
  BuildContext context, {
  required String clientName,
  required String contact,
}) => Sheet.show<bool>(
  context,
  title: context.l10n.clientCopySend,
  child: _SendCopyForm(clientName: clientName, contact: contact),
);

class _SendCopyForm extends StatefulWidget {
  const _SendCopyForm({required this.clientName, required this.contact});

  final String clientName;
  final String contact;

  @override
  State<_SendCopyForm> createState() => _SendCopyFormState();
}

class _SendCopyFormState extends State<_SendCopyForm> {
  bool _agreed = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final kind = CopyContact.of(widget.contact);
    final contact = widget.contact.trim();
    final agreed = l10n.clientCopyAgreed(widget.clientName);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        Text(switch (kind) {
          CopyContact.email => l10n.clientCopyEmailBody(
            widget.clientName,
            contact,
          ),
          CopyContact.phone => l10n.clientCopyTextBody(
            widget.clientName,
            contact,
          ),
          null => l10n.clientCopyNoContact,
        }, style: type.body.copyWith(color: colors.textSecondary)),
        Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            AppSwitch(
              value: _agreed,
              semanticLabel: agreed,
              onChanged: kind == null
                  ? null
                  : (value) => setState(() => _agreed = value),
            ),
            Expanded(child: Text(agreed, style: type.body)),
          ],
        ),
        Button(
          label: l10n.clientShareSend,
          expand: true,
          onPressed: _agreed && kind != null
              ? () => Navigator.of(context).pop(true)
              : null,
        ),
      ],
    );
  }
}
