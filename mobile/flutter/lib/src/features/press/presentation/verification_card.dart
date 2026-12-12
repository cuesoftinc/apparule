import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:material_ui/material_ui.dart';

/// The status line of a staff check, in words.
String verificationLabel(BuildContext context, VerificationStatus status) {
  final l10n = context.l10n;
  return switch (status) {
    VerificationStatus.unverified => l10n.verificationUnverified,
    VerificationStatus.pending => l10n.verificationPending,
    VerificationStatus.verified => l10n.verificationVerified,
    VerificationStatus.rejected => l10n.verificationRejected,
  };
}

/// What a press or buyer account shows for its staff check: the status, the
/// reason a request was turned down, and the request form while one can be
/// sent.
class VerificationCard extends StatefulWidget {
  const VerificationCard({
    required this.verification,
    required this.onRequest,
    super.key,
  });

  final Verification verification;
  final Future<void> Function(String evidenceUrl, String note) onRequest;

  @override
  State<VerificationCard> createState() => _VerificationCardState();
}

class _VerificationCardState extends State<VerificationCard> {
  final TextEditingController _url = TextEditingController();
  final TextEditingController _note = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _url.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    await widget.onRequest(_url.text.trim(), _note.text.trim());
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final v = widget.verification;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AppSectionHead(l10n.verificationSection),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Text(
                verificationLabel(context, v.status),
                style: context.appType.bodyStrong,
              ),
              if (v.status == VerificationStatus.rejected &&
                  v.decisionNote.isNotEmpty)
                Text(
                  v.decisionNote,
                  style: context.appType.body.copyWith(
                    color: context.appColors.textSecondary,
                  ),
                ),
              if (v.canRequest) ...<Widget>[
                AppTextField(
                  label: l10n.verificationEvidenceUrl,
                  hintText: l10n.fieldHintUrl,
                  controller: _url,
                  keyboardType: TextInputType.url,
                  enabled: !_sending,
                ),
                AppTextField(
                  label: l10n.verificationNote,
                  hintText: l10n.fieldHintNoteStaff,
                  controller: _note,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 500,
                  enabled: !_sending,
                ),
                Button(
                  label: l10n.verificationRequest,
                  kind: ButtonKind.secondary,
                  loading: _sending,
                  onPressed: _sending ? null : () => unawaited(_send()),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
