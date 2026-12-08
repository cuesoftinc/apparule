/// The C8 dispute/decline/quote/ship/confirm sheets (canvas C8-dispute,
/// C8-decline; web sibling `OrderActionSheets.tsx`). Sheets are the armed
/// rung of the danger ladder — their confirm buttons are FILLED
/// destructive and the danger sheets are born DISARMED (CLASS 5: the
/// reason starts null and the destructive CTA stays disabled until one is
/// deliberately picked); the row-level entries on the detail screen stay
/// quiet-danger (ButtonKind.quietDanger).
library;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_date_sheet.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/parse_amount.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Dispute reason display copy (order-lifecycle.md §1 reasons).
String disputeReasonLabel(BuildContext context, DisputeReason reason) {
  final l10n = context.l10n;
  return switch (reason) {
    DisputeReason.notReceived => l10n.disputeReasonNotReceived,
    DisputeReason.notAsDescribed => l10n.disputeReasonNotAsDescribed,
    DisputeReason.sizeWrong => l10n.disputeReasonSizeWrong,
    DisputeReason.other => l10n.disputeReasonOther,
  };
}

/// Decline reason display copy (flows/designer.md §2 reasons).
String declineReasonLabel(BuildContext context, DeclineReason reason) {
  final l10n = context.l10n;
  return switch (reason) {
    DeclineReason.workload => l10n.declineReasonWorkload,
    DeclineReason.outOfSpecialty => l10n.declineReasonOutOfSpecialty,
    DeclineReason.budgetTooLow => l10n.declineReasonBudgetTooLow,
    DeclineReason.timelineTooTight => l10n.declineReasonTimelineTooTight,
    DeclineReason.other => l10n.declineReasonOther,
  };
}

/// C8 dispute sheet — resolves with the picked reason + note, or null.
Future<(DisputeReason, String?)?> showDisputeSheet(BuildContext context) {
  return Sheet.show<(DisputeReason, String?)>(
    context,
    title: context.l10n.disputeTitle,
    child: const _DisputeForm(),
  );
}

/// C8 decline sheet (designer) — resolves with the picked reason + the
/// optional note to the customer (D04 — the note rides the repository
/// call, web `DeclineSheet` parity), or null.
Future<(DeclineReason, String?)?> showDeclineSheet(BuildContext context) {
  return Sheet.show<(DeclineReason, String?)>(
    context,
    title: context.l10n.declineTitle,
    child: const _DeclineForm(),
  );
}

/// C8 ship sheet (designer) — resolves with the optional tracking number
/// (D10 — web `ShipSheet` parity; a null record field means "shipped
/// without tracking", a null result means dismissed).
Future<({String? tracking})?> showShipSheet(BuildContext context) {
  return Sheet.show<({String? tracking})>(
    context,
    title: context.l10n.shipSheetTitle,
    child: const _ShipForm(),
  );
}

/// Generic armed confirm (web `ConfirmSheet` parity) — the rung between
/// a quiet(-danger) row and an irreversible transition (D08/D09):
/// confirm-delivery releases the payout, withdraw/reject cancels the
/// order. Resolves true only on the explicit confirm tap.
Future<bool?> showOrderConfirmSheet(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  bool destructive = false,
}) {
  return Sheet.show<bool>(
    context,
    title: title,
    child: _ConfirmForm(
      body: body,
      confirmLabel: confirmLabel,
      destructive: destructive,
    ),
  );
}

/// Designer quote sheet — resolves with (kobo amount, due date), or null.
Future<(int, DateTime)?> showQuoteSheet(
  BuildContext context, {
  required String currency,
  int? suggestedCents,
}) {
  return Sheet.show<(int, DateTime)>(
    context,
    title: context.l10n.quoteSheetTitle,
    child: _QuoteForm(currency: currency, suggestedCents: suggestedCents),
  );
}

/// The footer line under a sheet's buttons.
Widget _footer(BuildContext context, String text) {
  final theme = Theme.of(context);
  final colors = theme.extension<AppColors>()!;
  final typography = theme.extension<AppTypography>()!;
  return Text(
    text,
    style: typography.caption.copyWith(color: colors.textSecondary),
  );
}

/// Reason select shared by the two danger sheets: the designed select field
/// and its option sheet. [value] starts null (CLASS 5: the sheet is born
/// disarmed, so no default reason ever lands silently); [hint] renders as
/// the unpicked placeholder.
class _ReasonSelect<T> extends StatelessWidget {
  const _ReasonSelect({
    required this.label,
    required this.value,
    required this.values,
    required this.labelOf,
    required this.onChanged,
    required this.hint,
  });

  final String label;
  final T? value;
  final List<T> values;
  final String Function(BuildContext, T) labelOf;
  final ValueChanged<T> onChanged;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return AppSelectField(
      label: label,
      value: value == null ? null : labelOf(context, value as T),
      hintText: hint,
      onPressed: () async {
        final picked = await showAppSelectSheet<T>(
          context,
          title: label,
          selected: value,
          options: <AppSelectOption<T>>[
            for (final reason in values)
              AppSelectOption<T>(
                value: reason,
                label: labelOf(context, reason),
              ),
          ],
        );
        if (picked != null) onChanged(picked);
      },
    );
  }
}

/// The dashed evidence dropzone (canvas C8-dispute): a visual affordance;
/// photo evidence upload rides the media wave.
class _EvidenceDropzone extends StatelessWidget {
  const _EvidenceDropzone();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    return CustomPaint(
      painter: _DashedRectPainter(color: colors.lineStrong, radius: radii.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpaceTokens.s24,
          horizontal: AppSpaceTokens.s16,
        ),
        child: Column(
          spacing: AppSpaceTokens.s4,
          children: <Widget>[
            Icon(LucideIcons.upload, size: 24, color: colors.textSecondary),
            Text(
              l10n.disputeEvidenceDrop,
              style: typography.bodyStrong.copyWith(color: colors.textPrimary),
            ),
            Text(
              l10n.disputeEvidenceMeta,
              textAlign: TextAlign.center,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedRectPainter extends CustomPainter {
  const _DashedRectPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    const dash = 5.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + dash), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

class _DisputeForm extends StatefulWidget {
  const _DisputeForm();

  @override
  State<_DisputeForm> createState() => _DisputeFormState();
}

class _DisputeFormState extends State<_DisputeForm> {
  // CLASS 5 (D11): born disarmed — the destructive confirm stays disabled
  // until a reason is deliberately picked (web DisputeSheet parity).
  DisputeReason? _reason;
  final TextEditingController _detail = TextEditingController();

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        _ReasonSelect<DisputeReason>(
          label: l10n.disputeReasonLabel,
          value: _reason,
          values: DisputeReason.values,
          labelOf: disputeReasonLabel,
          onChanged: (reason) => setState(() => _reason = reason),
          hint: l10n.disputeReasonPlaceholder,
        ),
        AppTextField(
          label: l10n.disputeDetailLabel,
          controller: _detail,
          maxLines: 4,
          maxLength: 500,
          hintText: l10n.disputeDetailHint,
        ),
        const _EvidenceDropzone(),
        Button(
          label: l10n.disputeSubmit,
          kind: ButtonKind.destructive,
          expand: true,
          // Arms only once a reason exists — never enabled on frame one.
          onPressed: _reason == null
              ? null
              : () => Navigator.of(context).pop((
                  _reason!,
                  _detail.text.trim().isEmpty ? null : _detail.text.trim(),
                )),
        ),
        _footer(context, l10n.disputeFooter),
      ],
    );
  }
}

class _DeclineForm extends StatefulWidget {
  const _DeclineForm();

  @override
  State<_DeclineForm> createState() => _DeclineFormState();
}

class _DeclineFormState extends State<_DeclineForm> {
  // CLASS 5 (D12): "reason required" means REQUIRED — no default applies
  // silently; the destructive confirm arms only on a deliberate pick.
  DeclineReason? _reason;
  final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        _ReasonSelect<DeclineReason>(
          label: l10n.declineReasonLabel,
          value: _reason,
          values: DeclineReason.values,
          labelOf: declineReasonLabel,
          onChanged: (reason) => setState(() => _reason = reason),
          hint: l10n.declineReasonPlaceholder,
        ),
        AppTextField(
          label: l10n.declineNoteLabel,
          controller: _note,
          maxLines: 4,
          maxLength: 500,
          hintText: l10n.declineNoteHint,
        ),
        Button(
          label: l10n.declineSubmit,
          kind: ButtonKind.destructive,
          expand: true,
          // D04: the note rides along; D12: disarmed until a reason lands.
          onPressed: _reason == null
              ? null
              : () => Navigator.of(context).pop((
                  _reason!,
                  _note.text.trim().isEmpty ? null : _note.text.trim(),
                )),
        ),
        _footer(context, l10n.declineFooter),
      ],
    );
  }
}

class _QuoteForm extends StatefulWidget {
  const _QuoteForm({required this.currency, this.suggestedCents});

  final String currency;
  final int? suggestedCents;

  @override
  State<_QuoteForm> createState() => _QuoteFormState();
}

class _QuoteFormState extends State<_QuoteForm> {
  late final TextEditingController _price = TextEditingController(
    text: widget.suggestedCents == null
        ? ''
        : minorToInput(widget.suggestedCents!, currency: widget.currency),
  );
  DateTime _dueAt = DateTime.now().add(const Duration(days: 14));

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  Future<void> _pickDate(BuildContext anchor) async {
    final l10n = context.l10n;
    final now = DateTime.now();
    final picked = await showAppDateSheet(
      context,
      anchor: anchor,
      title: l10n.quoteDueLabel,
      confirmLabel: l10n.dateSheetConfirm,
      previousMonthLabel: l10n.dateSheetPreviousMonth,
      nextMonthLabel: l10n.dateSheetNextMonth,
      initial: _dueAt,
      first: now,
      last: now.add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _dueAt = picked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // CLASS 8/D05: the shared parser — the sheet's own "45,000" hint
    // format must never disable the CTA.
    final kobo = parseAmountMinor(_price.text, currency: widget.currency);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        AppTextField(
          label: l10n.quotePriceLabel(currencySymbol(widget.currency)),
          controller: _price,
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
          hintText: '45,000',
        ),
        Builder(
          builder: (field) => AppSelectField(
            label: l10n.quoteDueLabel,
            icon: LucideIcons.calendar,
            value:
                '${_dueAt.year}-'
                '${_dueAt.month.toString().padLeft(2, '0')}-'
                '${_dueAt.day.toString().padLeft(2, '0')}',
            onPressed: () => _pickDate(field),
          ),
        ),
        Button(
          label: l10n.quoteSubmit,
          expand: true,
          onPressed: kobo == null || kobo <= 0
              ? null
              : () => Navigator.of(context).pop((kobo, _dueAt)),
        ),
        _footer(context, l10n.quoteFooter),
      ],
    );
  }
}

/// D10 — the mark-shipped form: one optional tracking field (web
/// `ShipSheet` parity; the CTA is primary, not destructive, since shipping
/// is the happy path).
class _ShipForm extends StatefulWidget {
  const _ShipForm();

  @override
  State<_ShipForm> createState() => _ShipFormState();
}

class _ShipFormState extends State<_ShipForm> {
  final TextEditingController _tracking = TextEditingController();

  @override
  void dispose() {
    _tracking.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        AppTextField(
          label: l10n.shipTrackingLabel,
          controller: _tracking,
          hintText: 'GIG-0000-LAG',
        ),
        Button(
          label: l10n.shipSubmit,
          expand: true,
          onPressed: () {
            final tracking = _tracking.text.trim();
            Navigator.of(
              context,
            ).pop((tracking: tracking.isEmpty ? null : tracking));
          },
        ),
        _footer(context, l10n.shipFooter),
      ],
    );
  }
}

/// D08/D09 — the generic armed confirm body: explainer copy over a
/// confirm and Cancel pair (web `ConfirmSheet` parity).
class _ConfirmForm extends StatelessWidget {
  const _ConfirmForm({
    required this.body,
    required this.confirmLabel,
    required this.destructive,
  });

  final String body;
  final String confirmLabel;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Text(
          body,
          style: typography.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpaceTokens.s4),
        Button(
          label: confirmLabel,
          kind: destructive ? ButtonKind.destructive : ButtonKind.primary,
          expand: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
        Button(
          label: l10n.sheetCancel,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
  }
}
