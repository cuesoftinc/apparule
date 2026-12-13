import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// Asks first, then resolves true only on the explicit confirm tap.
Future<bool> showConfirmSheet(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  String? cancelLabel,
  Widget? lead,
  bool destructive = true,
}) async {
  final confirmed = await Sheet.show<bool>(
    context,
    title: title,
    child: ConfirmSheet(
      body: body,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      lead: lead,
      destructive: destructive,
    ),
  );
  return confirmed ?? false;
}

/// The one confirm body: optional lead, centred body, confirm and cancel.
class ConfirmSheet extends StatelessWidget {
  const ConfirmSheet({
    required this.body,
    required this.confirmLabel,
    this.cancelLabel,
    this.lead,
    this.destructive = true,
    super.key,
  });

  final String body;
  final String confirmLabel;
  final String? cancelLabel;
  final Widget? lead;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (lead != null) ...<Widget>[
          Center(child: lead),
          const SizedBox(height: AppSpaceTokens.s12),
        ],
        Text(
          body,
          textAlign: TextAlign.center,
          style: context.appType.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: confirmLabel,
          kind: destructive ? ButtonKind.destructive : ButtonKind.primary,
          expand: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        Button(
          label: cancelLabel ?? context.l10n.sheetCancel,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
  }
}
