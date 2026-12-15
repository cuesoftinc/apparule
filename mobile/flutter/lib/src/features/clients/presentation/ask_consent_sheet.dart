import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/clients/presentation/send_copy_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// Ask for Consent (B11): says where the link goes and which measurements the
/// customer's page will list. Resolves true once the designer sends it.
Future<bool?> showAskConsentSheet(
  BuildContext context, {
  required String clientName,
  required String contact,
  required List<String> measures,
}) => Sheet.show<bool>(
  context,
  title: context.l10n.clientConsentAsk,
  child: _AskConsentForm(
    clientName: clientName,
    contact: contact,
    measures: measures,
  ),
);

class _AskConsentForm extends StatelessWidget {
  const _AskConsentForm({
    required this.clientName,
    required this.contact,
    required this.measures,
  });

  final String clientName;
  final String contact;
  final List<String> measures;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final kind = CopyContact.of(contact);
    final where = contact.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        Text(switch (kind) {
          CopyContact.email => l10n.clientConsentEmailBody(clientName, where),
          CopyContact.phone => l10n.clientConsentTextBody(clientName, where),
          null => l10n.clientCopyNoContact,
        }, style: type.body.copyWith(color: colors.textSecondary)),
        Text(
          l10n.clientConsentMeasures,
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
        Text(
          <String>[
            for (final name in measures) humanizeMeasureName(name, l10n),
          ].join(', '),
          style: type.body,
        ),
        Button(
          label: l10n.clientShareSend,
          expand: true,
          onPressed: kind == null || measures.isEmpty
              ? null
              : () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}
