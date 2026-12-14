import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:apparule/src/features/wholesale/presentation/orders_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// One order: its lines and totals, the notes, and what the signed-in side
/// can do next: the buyer cancels before acceptance; the designer accepts
/// (confirming or changing each unit price and naming a lead time), declines
/// with a reason, and marks an accepted order fulfilled.
class WholesaleOrderScreen extends ConsumerStatefulWidget {
  const WholesaleOrderScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<WholesaleOrderScreen> createState() =>
      _WholesaleOrderScreenState();
}

class _WholesaleOrderScreenState extends ConsumerState<WholesaleOrderScreen> {
  bool _busy = false;

  /// Runs [action], then reads the order and the lists again. A 409 means the
  /// other side moved first.
  Future<void> _act(
    Future<void> Function(WholesaleRepository repo) action,
    String done,
  ) async {
    final l10n = context.l10n;
    setState(() => _busy = true);
    var moved = false;
    final ok = await runAction(context, () async {
      try {
        await action(ref.read(wholesaleRepositoryProvider));
      } on Object catch (error) {
        if (error is! ApiFailure || error.code != 'order_state') rethrow;
        moved = true;
      }
    }, failureText: l10n.orderActionFailed);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    ref
      ..invalidate(wholesaleOrderProvider(widget.id))
      ..invalidate(wholesaleOrdersProvider);
    showAppToast(
      context,
      moved ? l10n.orderAlreadyMoved : done,
      kind: moved ? ToastKind.info : ToastKind.success,
    );
  }

  Future<void> _accept(WholesaleOrder order) async {
    final l10n = context.l10n;
    final answer = await Sheet.show<_Acceptance>(
      context,
      title: l10n.orderAcceptTitle,
      child: _AcceptForm(order: order),
    );
    if (answer == null || !mounted) return;
    await _act(
      (repo) => repo.acceptOrder(
        order.id,
        note: answer.note,
        leadTimeDays: answer.leadTimeDays,
        unitPrices: answer.unitPrices,
      ),
      l10n.orderAcceptedToast,
    );
  }

  Future<void> _decline(WholesaleOrder order) async {
    final l10n = context.l10n;
    final note = await Sheet.show<String>(
      context,
      title: l10n.orderDeclineTitle,
      child: WholesaleNoteForm(
        label: l10n.orderDeclineNote,
        hint: l10n.orderDeclineHint,
        confirmLabel: l10n.orderDeclineTitle,
        required: true,
      ),
    );
    if (note == null || !mounted) return;
    await _act(
      (repo) => repo.declineOrder(order.id, note: note),
      l10n.orderDeclinedToast,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final order = ref.watch(wholesaleOrderProvider(widget.id));
    return CapabilityGate(
      capability: Capability.pressBuyers,
      child: LivePage(
        title: l10n.orderDetailTitle,
        body: switch (order) {
          AsyncValue(:final value?) => _body(context, value),
          AsyncError(:final error) when isNotFound(error) =>
            LiveStateView.empty(icon: AppIcons.bag, title: l10n.orderMissing),
          AsyncError() => LiveLoadFailed(
            title: l10n.wholesaleOrdersLoadFailed,
            onRetry: () => ref.invalidate(wholesaleOrderProvider(widget.id)),
          ),
          _ => const _OrderSkeleton(),
        },
      ),
    );
  }

  Widget _body(BuildContext context, WholesaleOrder order) {
    final l10n = context.l10n;
    final muted = context.appType.body.copyWith(
      color: context.appColors.textSecondary,
    );
    final requested = order.state == OrderState.requested;
    return ListView(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      children: <Widget>[
        Row(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            Expanded(
              child: UserText(
                order.counterpartName,
                style: context.appType.heading,
              ),
            ),
            AppBadge(
              label: orderStateLabel(context, order.state),
              kind: orderBadgeKind(order.state),
              icon: orderStateIcon(order.state),
            ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s4),
        Text(
          l10n.wholesaleOrderSummary(
            order.totalUnits,
            formatMoney(order.totalMinor, currency: order.currency),
          ),
          style: context.appType.bodyStrong,
        ),
        if (order.leadTimeDays case final days?)
          Text(l10n.wholesaleLead(days), style: muted),
        if (order.note.isNotEmpty)
          UserText(l10n.orderBuyerNote(order.note), style: muted),
        if (order.decisionNote.isNotEmpty)
          UserText(l10n.orderDecisionNote(order.decisionNote), style: muted),
        const SizedBox(height: AppSpaceTokens.s8),
        for (final line in order.lines)
          AppFlatRow(
            icon: AppIcons.shirt,
            title: line.caption,
            detail: l10n.orderLineDetail(
              line.sizeLabel,
              line.quantity,
              formatMoney(line.priceMinor, currency: order.currency),
            ),
            value: formatMoney(line.totalMinor, currency: order.currency),
            chevron: false,
          ),
        const SizedBox(height: AppSpaceTokens.s16),
        if (!order.asDesigner && requested)
          Button(
            label: l10n.orderCancel,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: _busy
                ? null
                : () => unawaited(
                    _act(
                      (repo) => repo.cancelOrder(order.id),
                      l10n.orderCancelledToast,
                    ),
                  ),
          ),
        if (order.asDesigner && requested) ...<Widget>[
          Button(
            label: l10n.orderAcceptTitle,
            expand: true,
            onPressed: _busy ? null : () => unawaited(_accept(order)),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          Button(
            label: l10n.orderDeclineTitle,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: _busy ? null : () => unawaited(_decline(order)),
          ),
        ],
        if (order.asDesigner && order.state == OrderState.accepted)
          Button(
            label: l10n.orderFulfill,
            expand: true,
            onPressed: _busy
                ? null
                : () => unawaited(
                    _act(
                      (repo) => repo.fulfillOrder(order.id),
                      l10n.orderFulfilledToast,
                    ),
                  ),
          ),
      ],
    );
  }
}

/// An order or sample page while it loads, in the loaded layout: the name
/// beside its state badge, the summary lines, `lines` rows and two buttons.
class _OrderSkeleton extends StatelessWidget {
  const _OrderSkeleton();

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpaceTokens.s16),
        children: <Widget>[
          Row(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Expanded(child: SkeletonText(style: type.heading, width: 180)),
              const Skeleton.block(width: 80, height: 24, radius: 12),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s4),
          SkeletonText(style: type.bodyStrong, width: 200),
          SkeletonText(style: type.body, width: 120),
          const SizedBox(height: AppSpaceTokens.s8),
          const AppFlatRowSkeleton(value: true, end: AppFlatSkeletonEnd.none),
          const AppFlatRowSkeleton(value: true, end: AppFlatSkeletonEnd.none),
          const SizedBox(height: AppSpaceTokens.s16),
          const SkeletonButton(),
          const SizedBox(height: AppSpaceTokens.s8),
          const SkeletonButton(),
        ],
      ),
    );
  }
}

/// The designer's answer to an order: the unit price of each line, a lead
/// time and a note.
class _Acceptance {
  const _Acceptance({
    required this.unitPrices,
    required this.leadTimeDays,
    required this.note,
  });

  final Map<String, int> unitPrices;
  final int? leadTimeDays;
  final String note;
}

class _AcceptForm extends StatefulWidget {
  const _AcceptForm({required this.order});

  final WholesaleOrder order;

  @override
  State<_AcceptForm> createState() => _AcceptFormState();
}

class _AcceptFormState extends State<_AcceptForm> {
  final Map<String, TextEditingController> _prices =
      <String, TextEditingController>{};
  final TextEditingController _lead = TextEditingController();
  final TextEditingController _note = TextEditingController();
  bool _invalid = false;

  int get _exponent => currencyExponent(widget.order.currency);

  @override
  void initState() {
    super.initState();
    for (final line in widget.order.lines) {
      _prices[line.id] = TextEditingController(
        text: (line.priceMinor / _pow10(_exponent)).toStringAsFixed(_exponent),
      );
    }
    final days = widget.order.leadTimeDays;
    if (days != null) _lead.text = '$days';
  }

  static int _pow10(int exponent) {
    var out = 1;
    for (var i = 0; i < exponent; i++) {
      out *= 10;
    }
    return out;
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[..._prices.values, _lead, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _confirm() {
    final prices = <String, int>{};
    for (final entry in _prices.entries) {
      final value = double.tryParse(entry.value.text.trim());
      if (value == null || value <= 0) {
        setState(() => _invalid = true);
        return;
      }
      prices[entry.key] = (value * _pow10(_exponent)).round();
    }
    final leadText = _lead.text.trim();
    final lead = leadText.isEmpty ? null : int.tryParse(leadText);
    if (leadText.isNotEmpty && (lead == null || lead < 1)) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop(
      _Acceptance(
        unitPrices: prices,
        leadTimeDays: lead,
        note: _note.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          for (final line in widget.order.lines)
            AppTextField(
              label: <String>[
                line.caption,
                l10n.wholesaleQtySize(line.sizeLabel),
                '${line.quantity}',
              ].join(' · '),
              hintText: l10n.fieldHintAmount,
              controller: _prices[line.id],
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
          AppTextField(
            label: l10n.wholesaleLeadField,
            hintText: l10n.fieldHintLeadDays,
            controller: _lead,
            keyboardType: TextInputType.number,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
            ],
          ),
          AppTextField(
            label: l10n.orderAcceptNote,
            hintText: l10n.fieldHintNoteBuyer,
            controller: _note,
            minLines: 2,
            maxLines: 4,
            maxLength: 500,
          ),
          if (_invalid)
            Text(
              l10n.orderInvalidAccept,
              style: context.appType.caption.copyWith(
                color: context.appColors.stateTight,
              ),
            ),
          Button(
            label: l10n.orderAcceptTitle,
            expand: true,
            onPressed: _confirm,
          ),
        ],
      ),
    );
  }
}

/// A note sheet for a decision; pops the trimmed note, and cannot be sent
/// empty when [required].
class WholesaleNoteForm extends StatefulWidget {
  const WholesaleNoteForm({
    required this.label,
    required this.confirmLabel,
    this.hint,
    this.required = false,
    super.key,
  });

  final String label;
  final String confirmLabel;
  final String? hint;
  final bool required;

  @override
  State<WholesaleNoteForm> createState() => _WholesaleNoteFormState();
}

class _WholesaleNoteFormState extends State<WholesaleNoteForm> {
  final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppSpaceTokens.s12,
    children: <Widget>[
      AppTextField(
        label: widget.label,
        hintText: widget.hint,
        controller: _note,
        minLines: 3,
        maxLines: 5,
        maxLength: 500,
      ),
      ListenableBuilder(
        listenable: _note,
        builder: (context, _) => Button(
          label: widget.confirmLabel,
          expand: true,
          onPressed: widget.required && _note.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_note.text.trim()),
        ),
      ),
    ],
  );
}
