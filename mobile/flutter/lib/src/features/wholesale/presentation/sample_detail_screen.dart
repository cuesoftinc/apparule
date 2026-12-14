import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:apparule/src/features/wholesale/presentation/order_detail_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/orders_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// One sample request: the look, size and notes, and the designer's next
/// step: approve, decline with a reason, then mark it shipped with the
/// shipping note or tracking.
class SampleRequestScreen extends ConsumerStatefulWidget {
  const SampleRequestScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<SampleRequestScreen> createState() =>
      _SampleRequestScreenState();
}

class _SampleRequestScreenState extends ConsumerState<SampleRequestScreen> {
  bool _busy = false;

  Future<void> _decide({
    required String title,
    required String label,
    required String done,
    required Future<void> Function(WholesaleRepository repo, String note) call,
    bool required = false,
    String? hint,
  }) async {
    final l10n = context.l10n;
    final note = await Sheet.show<String>(
      context,
      title: title,
      child: WholesaleNoteForm(
        label: label,
        hint: hint,
        confirmLabel: title,
        required: required,
      ),
    );
    if (note == null || !mounted) return;
    setState(() => _busy = true);
    var moved = false;
    final ok = await runAction(context, () async {
      try {
        await call(ref.read(wholesaleRepositoryProvider), note);
      } on Object catch (error) {
        if (error is! ApiFailure || error.code != 'sample_state') rethrow;
        moved = true;
      }
    }, failureText: l10n.orderActionFailed);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    ref
      ..invalidate(sampleRequestProvider(widget.id))
      ..invalidate(sampleRequestsProvider);
    showAppToast(
      context,
      moved ? l10n.orderAlreadyMoved : done,
      kind: moved ? ToastKind.info : ToastKind.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sample = ref.watch(sampleRequestProvider(widget.id));
    return CapabilityGate(
      capability: Capability.pressBuyers,
      child: LivePage(
        title: l10n.sampleDetailTitle,
        body: switch (sample) {
          AsyncValue(:final value?) => _body(context, value),
          AsyncError(:final error) when isNotFound(error) =>
            LiveStateView.empty(
              icon: AppIcons.shirt,
              title: l10n.sampleMissing,
            ),
          AsyncError() => LiveLoadFailed(
            title: l10n.wholesaleOrdersLoadFailed,
            onRetry: () => ref.invalidate(sampleRequestProvider(widget.id)),
          ),
          _ => const _SampleSkeleton(),
        },
      ),
    );
  }

  Widget _body(BuildContext context, SampleRequest sample) {
    final l10n = context.l10n;
    final muted = context.appType.body.copyWith(
      color: context.appColors.textSecondary,
    );
    return ListView(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      children: <Widget>[
        Row(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            Expanded(
              child: UserText(
                sample.counterpartName,
                style: context.appType.heading,
              ),
            ),
            AppBadge(
              label: sampleStateLabel(context, sample.state),
              kind: sampleBadgeKind(sample.state),
              icon: sampleStateIcon(sample.state),
            ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s4),
        UserText(sample.caption, style: context.appType.bodyStrong),
        Text(l10n.wholesaleQtySize(sample.sizeLabel), style: muted),
        if (sample.note.isNotEmpty)
          UserText(l10n.orderBuyerNote(sample.note), style: muted),
        if (sample.decisionNote.isNotEmpty)
          UserText(l10n.orderDecisionNote(sample.decisionNote), style: muted),
        const SizedBox(height: AppSpaceTokens.s16),
        if (sample.asDesigner &&
            sample.state == SampleState.requested) ...<Widget>[
          Button(
            label: l10n.sampleApproveTitle,
            expand: true,
            onPressed: _busy
                ? null
                : () => unawaited(
                    _decide(
                      title: l10n.sampleApproveTitle,
                      label: l10n.orderAcceptNote,
                      done: l10n.sampleApprovedToast,
                      call: (repo, note) =>
                          repo.approveSample(sample.id, note: note),
                    ),
                  ),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          Button(
            label: l10n.sampleDeclineTitle,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: _busy
                ? null
                : () => unawaited(
                    _decide(
                      title: l10n.sampleDeclineTitle,
                      label: l10n.orderDeclineNote,
                      hint: l10n.sampleDeclineHint,
                      required: true,
                      done: l10n.sampleDeclinedToast,
                      call: (repo, note) =>
                          repo.declineSample(sample.id, note: note),
                    ),
                  ),
          ),
        ],
        if (sample.asDesigner && sample.state == SampleState.approved)
          Button(
            label: l10n.sampleShipTitle,
            expand: true,
            onPressed: _busy
                ? null
                : () => unawaited(
                    _decide(
                      title: l10n.sampleShipTitle,
                      label: l10n.sampleShipNote,
                      done: l10n.sampleShippedToast,
                      call: (repo, note) =>
                          repo.shipSample(sample.id, note: note),
                    ),
                  ),
          ),
      ],
    );
  }
}

/// A sample request while it loads, in the loaded layout: the name beside its
/// state badge, the look, the size line and two buttons.
class _SampleSkeleton extends StatelessWidget {
  const _SampleSkeleton();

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
          SkeletonText(style: type.bodyStrong, width: 160),
          SkeletonText(style: type.body, width: 100),
          const SizedBox(height: AppSpaceTokens.s16),
          const SkeletonButton(),
          const SizedBox(height: AppSpaceTokens.s8),
          const SkeletonButton(),
        ],
      ),
    );
  }
}
