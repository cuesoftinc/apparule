import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/status_pill.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/parse_amount.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:apparule/src/features/orders/presentation/country_field.dart';
import 'package:apparule/src/features/orders/presentation/pad/pad_page.dart';
import 'package:apparule/src/features/orders/presentation/request_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// The padding every request step shares: [kPadInset] sides, the step
/// indicator sits above it.
const EdgeInsets _stepPadding = EdgeInsets.fromLTRB(
  kPadInset,
  AppLayoutTokens.blockGap,
  kPadInset,
  AppSpaceTokens.s32,
);

/// A step's call to action at its designed size: the full width of a
/// phone-wide step, never wider than [kPadButtonMax] in a wider pane.
class PadCta extends StatelessWidget {
  const PadCta({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: kPadButtonMax),
      child: child,
    ),
  );
}

/// The step indicator over a step's body, as the iPad request frames draw it.
class PadStepFrame extends StatelessWidget {
  const PadStepFrame({
    required this.step,
    required this.steps,
    required this.child,
    super.key,
  });

  final int step;
  final int steps;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AppStepFrame(
      padding: const EdgeInsets.fromLTRB(
        kPadInset,
        AppSpaceTokens.s32,
        kPadInset,
        0,
      ),
      indicator: AppStepIndicator(
        step: step,
        steps: steps,
        label: context.l10n.requestStepTitle(step, steps),
      ),
      child: child,
    );
  }
}

/// The heading and the line under it that open a request step.
class _StepHeading extends StatelessWidget {
  const _StepHeading(this.title, {this.sub});

  final String title;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: type.heading.copyWith(color: colors.textPrimary)),
        if (sub != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
            child: Text(
              sub!,
              style: type.body.copyWith(color: colors.textSecondary),
            ),
          ),
        const SizedBox(height: AppSpaceTokens.s8),
      ],
    );
  }
}

/// Step 1: the vault snapshots as radio rows, the newest chosen.
class PadSnapshotStep extends StatelessWidget {
  const PadSnapshotStep({
    required this.sessions,
    required this.selectedId,
    required this.onSelect,
    required this.now,
    required this.cta,
    super.key,
  });

  final List<MeasurementSession> sessions;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final DateTime now;
  final Widget? cta;

  static StatusPillValue freshnessOf(MeasurementSession session, DateTime now) {
    final days = now.difference(session.createdAt).inDays;
    if (days < 30) return StatusPillValue.fresh;
    if (days < 90) return StatusPillValue.aging;
    return StatusPillValue.stale;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    MeasurementSession? selected;
    for (final session in sessions) {
      if (session.id == selectedId) selected = session;
    }

    String detailOf(MeasurementSession session) {
      final preview = session.measurements
          .take(2)
          .map(
            (m) =>
                '${humanizeMeasureName(m.name, l10n).toLowerCase()} '
                '${formatCm(m.valueCm)}',
          )
          .join(' · ');
      final method = session.isManual
          ? l10n.vaultSessionManual
          : l10n.vaultSessionScan;
      return '$method · '
          '${l10n.requestSnapshotMeta(session.measurements.length, preview)}';
    }

    return ListView(
      padding: _stepPadding,
      children: <Widget>[
        _StepHeading(l10n.requestStep1Heading, sub: l10n.padRequestStep1Sub),
        if (selected != null &&
            freshnessOf(selected, now) == StatusPillValue.stale)
          AppBannerRow(
            icon: AppIcons.alertCircle,
            iconColor: colors.stateTight,
            title: l10n.requestStaleTitle,
            message: l10n.requestStaleBody,
          ),
        for (final session in sessions)
          ColoredBox(
            color: session.id == selectedId
                ? colors.accentTint.withValues(alpha: 0.5)
                : AppFixedColors.clear,
            child: AppChoiceRow(
              title: formatMonthDayYear(session.createdAt),
              detail: detailOf(session),
              trailing: AppBadge(
                label: freshnessOf(session, now).label(context.l10n),
                kind: freshnessBadgeOf(freshnessOf(session, now)),
                icon: freshnessIconOf(freshnessOf(session, now)),
              ),
              selected: session.id == selectedId,
              onChanged: (_) => onSelect(session.id),
            ),
          ),
        const SizedBox(height: AppLayoutTokens.sectionGap),
        if (cta != null) PadCta(child: cta!),
      ],
    );
  }
}

/// Step 2: who it goes to, the budget and the notes, as underlined fields.
class PadDetailsStep extends StatelessWidget {
  const PadDetailsStep({
    required this.choices,
    required this.notes,
    required this.budget,
    required this.recipient,
    required this.line1,
    required this.city,
    required this.state,
    required this.country,
    required this.postal,
    required this.phone,
    required this.errors,
    required this.needBy,
    required this.onPickNeedBy,
    required this.onFieldChanged,
    required this.budgetBelowBase,
    required this.turnaroundDays,
    required this.currency,
    required this.cta,
    super.key,
  });

  final List<Widget> choices;
  final TextEditingController notes;
  final TextEditingController budget;
  final TextEditingController recipient;
  final TextEditingController line1;
  final TextEditingController city;
  final TextEditingController state;
  final TextEditingController country;
  final TextEditingController postal;
  final TextEditingController phone;

  /// The server's errors by API field name.
  final Map<String, String> errors;
  final DateTime? needBy;

  /// Opens the need-by picker beside the field (its context).
  final ValueChanged<BuildContext> onPickNeedBy;
  final VoidCallback onFieldChanged;
  final bool budgetBelowBase;
  final int? turnaroundDays;
  final String currency;
  final Widget? cta;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget field(
      String label,
      TextEditingController controller, {
      String? hint,
      String? helper,
      String? unit,
      bool unitLeading = false,
      String? error,
      TextInputType? keyboardType,
      int maxLines = 1,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: AppLayoutTokens.blockGap),
      child: AppTextField(
        underline: true,
        label: label,
        controller: controller,
        hintText: hint,
        helperText: helper,
        errorText: error,
        invalid: error != null,
        unit: unit,
        unitLeading: unitLeading,
        keyboardType: keyboardType,
        minLines: maxLines > 1 ? 1 : null,
        maxLines: maxLines,
        onChanged: (_) => onFieldChanged(),
      ),
    );

    return ListView(
      padding: _stepPadding,
      children: <Widget>[
        ...choices,
        field(
          l10n.requestNotesLabel,
          notes,
          hint: l10n.padRequestHintNotes,
          maxLines: 3,
        ),
        field(
          l10n.requestBudgetLabel,
          budget,
          hint: formatMoney(
            majorToMinor(45000, currency: currency),
            currency: currency,
          ).replaceFirst(currencySymbol(currency), '').trim(),
          unit: currencySymbol(currency),
          unitLeading: true,
          keyboardType: TextInputType.number,
          helper: budgetBelowBase ? l10n.padRequestBudgetBelow : null,
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: AppLayoutTokens.blockGap),
          child: Builder(
            builder: (field) => AppSelectField(
              label: l10n.requestNeedByLabel,
              icon: AppIcons.calendar,
              value: needBy == null ? null : formatMonthDayYear(needBy!),
              hintText: l10n.requestNeedByHint,
              onPressed: () => onPickNeedBy(field),
            ),
          ),
        ),
        if (turnaroundDays case final days?)
          Padding(
            padding: const EdgeInsets.only(bottom: AppLayoutTokens.blockGap),
            child: AppBanner(
              message: l10n.requestTurnaroundWarning(days),
              tone: BannerTone.warn,
            ),
          ),
        AppSectionHead(l10n.requestDeliveryHeading, inset: 0),
        const SizedBox(height: AppLayoutTokens.itemGap),
        field(
          l10n.requestRecipientName,
          recipient,
          hint: l10n.padRequestHintName,
          error: errors['name'],
        ),
        field(
          l10n.requestAddressLine1,
          line1,
          hint: l10n.padRequestHintAddress,
          error: errors['line1'],
        ),
        field(
          l10n.requestCity,
          city,
          hint: l10n.padRequestHintCity,
          error: errors['city'],
        ),
        field(l10n.requestState, state, error: errors['state']),
        Padding(
          padding: const EdgeInsets.only(bottom: AppLayoutTokens.blockGap),
          child: CountryField(
            controller: country,
            label: l10n.requestCountry,
            errorText: errors['country'],
            onChanged: onFieldChanged,
          ),
        ),
        field(l10n.shippingPostalCode, postal, error: errors['postal_code']),
        field(
          l10n.requestPhone,
          phone,
          keyboardType: TextInputType.phone,
          error: errors['phone'],
        ),
        const SizedBox(height: AppLayoutTokens.itemGap),
        if (cta != null) PadCta(child: cta!),
      ],
    );
  }
}

/// Step 3: the request as icon rows, any send failure above them, and the
/// submit under them.
class PadReviewStep extends StatefulWidget {
  const PadReviewStep({
    required this.requestContext,
    required this.session,
    required this.needBy,
    required this.notes,
    required this.budget,
    required this.recipient,
    required this.line1,
    required this.city,
    required this.failure,
    required this.cta,
    super.key,
  });

  final RequestContext requestContext;
  final MeasurementSession? session;
  final DateTime? needBy;
  final String notes;
  final String budget;
  final String recipient;
  final String line1;
  final String city;
  final OrderErrorCode? failure;
  final Widget? cta;

  @override
  State<PadReviewStep> createState() => _PadReviewStepState();
}

class _PadReviewStepState extends State<PadReviewStep> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final post = widget.requestContext.post;
    final session = widget.session;
    final method =
        (session?.isManual ?? false
                ? l10n.vaultSessionManual
                : l10n.vaultSessionScan)
            .toLowerCase();
    final budgetMinor = parseAmountMinor(
      widget.budget,
      currency: post.currency,
    );
    final price = post.basePriceCents == null
        ? null
        : formatMoney(post.basePriceCents!, currency: post.currency);

    Widget row(
      IconData icon,
      String title,
      String detail, {
      VoidCallback? onPressed,
      Widget? trailing,
    }) {
      final content = Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s16,
          vertical: AppSpaceTokens.s8,
        ),
        child: Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Icon(icon, size: AppIconTokens.md, color: colors.textPrimary),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.body.copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.caption.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      );
      if (onPressed == null) return content;
      return AppPressable(
        onPressed: onPressed,
        semanticLabel: title,
        excludeSemantics: true,
        builder: (context, state) => Stack(
          children: <Widget>[
            content,
            ...appControlOverlays(
              context,
              state,
              radius: BorderRadius.circular(context.appRadii.md),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: _stepPadding,
      children: <Widget>[
        _StepHeading(l10n.requestStep3Heading),
        if (widget.failure case final failure?)
          AppBannerRow(
            icon: AppIcons.alertCircle,
            iconColor: failure == OrderErrorCode.duplicateRequest
                ? colors.stateTight
                : colors.stateDanger,
            title: failure == OrderErrorCode.duplicateRequest
                ? l10n.requestDuplicateFailed
                : l10n.padRequestSendFailedTitle,
            message: failure == OrderErrorCode.duplicateRequest
                ? l10n.padRequestDuplicateBody
                : l10n.padRequestSendFailedBody,
          ),
        row(
          AppIcons.shirt,
          post.caption.split(' — ').first,
          price == null
              ? post.designer.username
              : l10n.padRequestReviewDesigner(post.designer.username, price),
        ),
        if (session != null) ...<Widget>[
          row(
            AppIcons.ruler,
            l10n.requestSnapshotValues(session.measurements.length),
            '${formatMonthDayYear(session.createdAt)} · $method',
            onPressed: () => setState(() => _open = !_open),
            trailing: Icon(
              _open ? AppIcons.chevronUp : AppIcons.chevronRight,
              size: AppIconTokens.sm,
              color: colors.textSecondary,
            ),
          ),
          if (_open)
            for (final m in session.measurements)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  kPadInset + 36,
                  AppSpaceTokens.s4,
                  kPadInset,
                  AppSpaceTokens.s4,
                ),
                child: AppValueLine(
                  label: humanizeMeasureName(m.name, context.l10n),
                  value: formatCm(m.valueCm),
                  emphasis: AppValueLineEmphasis.value,
                ),
              ),
        ],
        row(
          AppIcons.mapPin,
          widget.recipient,
          <String>[
            widget.line1,
            widget.city,
          ].where((part) => part.trim().isNotEmpty).join(', '),
        ),
        if (widget.needBy != null)
          row(
            AppIcons.calendar,
            l10n.requestReviewNeedBy,
            formatMonthDayYear(widget.needBy!),
          ),
        if (widget.notes.trim().isNotEmpty)
          row(AppIcons.fileText, l10n.padDetailsNotes, widget.notes.trim()),
        row(
          AppIcons.creditCard,
          l10n.requestBudgetLabel,
          budgetMinor == null
              ? '—'
              : formatMoney(budgetMinor, currency: post.currency),
        ),
        const SizedBox(height: AppLayoutTokens.sectionGap),
        if (widget.cta != null) PadCta(child: widget.cta!),
      ],
    );
  }
}

/// Step 1 while the snapshots load: three row placeholders and a Continue
/// that waits.
class PadSnapshotLoading extends StatelessWidget {
  const PadSnapshotLoading({required this.cta, super.key});

  final Widget cta;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: _stepPadding,
      children: <Widget>[
        _StepHeading(l10n.requestStep1Heading, sub: l10n.padRequestStep1Sub),
        for (var i = 0; i < 3; i++)
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s16,
              vertical: AppSpaceTokens.s8,
            ),
            child: Row(
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                Skeleton.bone(height: 44, width: 44, circle: true),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpaceTokens.s8,
                    children: <Widget>[
                      Skeleton.bone(height: 10, width: 160),
                      Skeleton.bone(height: 10, width: 100),
                    ],
                  ),
                ),
                Skeleton.bone(height: 10, width: 24),
              ],
            ),
          ),
        const SizedBox(height: AppLayoutTokens.sectionGap),
        PadCta(child: cta),
      ],
    );
  }
}

/// Step 1 when the snapshots could not load: the heading, then the error.
class PadSnapshotError extends StatelessWidget {
  const PadSnapshotError({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // The state stands in the room under the heading, and the step scrolls
    // when large text needs more room than it has.
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  kPadInset,
                  AppSpaceTokens.s16,
                  kPadInset,
                  0,
                ),
                child: _StepHeading(
                  l10n.requestStep1Heading,
                  sub: l10n.padRequestStep1Sub,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppSpaceTokens.s40,
                ),
                child: StateMessage(
                  kind: StateMessageKind.error,
                  icon: AppIcons.alertCircle,
                  title: l10n.padRequestLoadFailedTitle,
                  body: l10n.padOrdersLoadFailedBody,
                  actionLabel: l10n.padTryAgain,
                  onAction: onRetry,
                ),
              ),
              const SizedBox(height: AppSpaceTokens.s40),
            ],
          ),
        ),
      ),
    );
  }
}

/// The badge tone of a snapshot's freshness on the request's first step.
AppBadgeKind freshnessBadgeOf(StatusPillValue value) => switch (value) {
  StatusPillValue.fresh => AppBadgeKind.fitsYou,
  StatusPillValue.aging => AppBadgeKind.tight,
  StatusPillValue.stale ||
  StatusPillValue.requested ||
  StatusPillValue.quoted ||
  StatusPillValue.paid ||
  StatusPillValue.inProgress ||
  StatusPillValue.shipped ||
  StatusPillValue.delivered ||
  StatusPillValue.refunded ||
  StatusPillValue.declined ||
  StatusPillValue.disputed ||
  StatusPillValue.cancelled => AppBadgeKind.rejected,
};

/// The glyph of a snapshot's freshness badge (the campaign Active play
/// glyph does not mean fresh).
IconData freshnessIconOf(StatusPillValue value) => switch (value) {
  StatusPillValue.fresh => AppIcons.circleCheck,
  StatusPillValue.aging => AppIcons.clock,
  StatusPillValue.stale ||
  StatusPillValue.requested ||
  StatusPillValue.quoted ||
  StatusPillValue.paid ||
  StatusPillValue.inProgress ||
  StatusPillValue.shipped ||
  StatusPillValue.delivered ||
  StatusPillValue.refunded ||
  StatusPillValue.declined ||
  StatusPillValue.disputed ||
  StatusPillValue.cancelled => AppIcons.alert,
};
