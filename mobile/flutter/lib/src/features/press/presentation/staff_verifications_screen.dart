import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/press/presentation/press_providers.dart';
import 'package:apparule/src/features/press/presentation/verification_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The staff queue of press and buyer accounts waiting to be verified: the
/// outlet or company details, the proof the applicant sent, and Approve or
/// Reject with a reason.
class StaffVerificationsScreen extends ConsumerStatefulWidget {
  const StaffVerificationsScreen({super.key});

  @override
  ConsumerState<StaffVerificationsScreen> createState() =>
      _StaffVerificationsScreenState();
}

class _StaffVerificationsScreenState
    extends ConsumerState<StaffVerificationsScreen> {
  VerificationKind _kind = VerificationKind.press;
  VerificationStatus _state = VerificationStatus.pending;

  Future<void> _approve(StaffVerification item) async {
    final l10n = context.l10n;
    await _decide(item, approve: true, note: '', done: l10n.staffApprovedToast);
  }

  Future<void> _reject(StaffVerification item) async {
    final note = await Sheet.show<String>(
      context,
      title: context.l10n.staffRejectTitle,
      child: const _RejectForm(),
    );
    if (note == null || !mounted) return;
    await _decide(
      item,
      approve: false,
      note: note,
      done: context.l10n.staffRejectedToast,
    );
  }

  Future<void> _decide(
    StaffVerification item, {
    required bool approve,
    required String note,
    required String done,
  }) async {
    final l10n = context.l10n;
    var settled = false;
    final ok = await runAction(context, () async {
      try {
        await ref
            .read(pressRepositoryProvider)
            .decideVerification(
              item.kind,
              item.person.username,
              approve: approve,
              note: note,
            );
      } on Object catch (error) {
        if (error is! ApiFailure || error.code != 'verification_not_pending') {
          rethrow;
        }
        settled = true;
      }
    }, failureText: l10n.staffDecisionFailed);
    if (!ok || !mounted) return;
    ref.invalidate(staffQueueProvider);
    showAppToast(
      context,
      settled ? l10n.staffAlreadyDecided : done,
      kind: settled ? ToastKind.info : ToastKind.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final queue = ref.watch(staffQueueProvider((_kind, _state)));
    return CapabilityGate(
      capability: Capability.pressBuyers,
      child: LivePage(
        title: l10n.staffVerificationsTitle,
        body: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(AppSpaceTokens.s16),
              child: AppSegmentedControl<VerificationKind>(
                selected: _kind,
                onChanged: (kind) => setState(() => _kind = kind),
                segments: <(VerificationKind, String)>[
                  (VerificationKind.press, l10n.staffKindPress),
                  (VerificationKind.buyer, l10n.staffKindBuyer),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              child: Row(
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  for (final state in VerificationStatus.values)
                    AppChip(
                      label: switch (state) {
                        VerificationStatus.pending => l10n.staffStatePending,
                        VerificationStatus.verified => l10n.staffStateVerified,
                        VerificationStatus.rejected => l10n.staffStateRejected,
                        VerificationStatus.unverified =>
                          l10n.staffStateUnverified,
                      },
                      selected: state == _state,
                      onPressed: () => setState(() => _state = state),
                    ),
                ],
              ),
            ),
            Expanded(
              child: switch (queue) {
                AsyncValue(:final value?)
                    when value.items.isEmpty && !value.hasMore =>
                  LiveStateView.empty(
                    icon: AppIcons.shieldCheck,
                    title: l10n.staffVerificationsEmpty,
                  ),
                AsyncValue(:final value?) =>
                  PagedChildrenView<StaffVerification>(
                    state: value,
                    notifier: ref.read(
                      staffQueueProvider((_kind, _state)).notifier,
                    ),
                    skeleton: const _QueueItemSkeleton(),
                    screenInsets: false,
                    children: <Widget>[
                      for (final item in value.items)
                        _QueueItem(
                          key: ValueKey<String>(
                            '${item.kind.name}:${item.person.username}',
                          ),
                          item: item,
                          onApprove: () => unawaited(_approve(item)),
                          onReject: () => unawaited(_reject(item)),
                        ),
                    ],
                  ),
                AsyncError() => LiveLoadFailed(
                  title: l10n.staffVerificationsLoadFailed,
                  onRetry: () => ref.invalidate(staffQueueProvider),
                ),
                _ => const ExcludeSemantics(
                  child: SingleChildScrollView(
                    physics: NeverScrollableScrollPhysics(),
                    child: Column(
                      children: <Widget>[
                        _QueueItemSkeleton(),
                        _QueueItemSkeleton(),
                        _QueueItemSkeleton(),
                      ],
                    ),
                  ),
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

AppBadgeKind _badgeKind(VerificationStatus status) => switch (status) {
  VerificationStatus.verified => AppBadgeKind.fitsYou,
  VerificationStatus.pending => AppBadgeKind.inReview,
  VerificationStatus.rejected => AppBadgeKind.rejected,
  VerificationStatus.unverified => AppBadgeKind.neutral,
};

class _QueueItem extends StatelessWidget {
  const _QueueItem({
    required this.item,
    required this.onApprove,
    required this.onReject,
    super.key,
  });

  final StaffVerification item;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  String _role(BuildContext context) {
    final role = item.detail.role;
    if (item.kind != VerificationKind.buyer) return role;
    return switch (role) {
      'retail_buyer' => context.l10n.buyerTypeRetail,
      'boutique' => context.l10n.buyerTypeBoutique,
      _ => role,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final muted = context.appType.body.copyWith(color: colors.textSecondary);
    final v = item.verification;
    final facts = <String>[
      _role(context),
      <String>[
        if (item.detail.city.isNotEmpty) item.detail.city,
        if (item.detail.country.isNotEmpty) item.detail.country,
      ].join(', '),
      item.detail.url,
    ].where((line) => line.isNotEmpty).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Row(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Expanded(
                child: UserText(item.name, style: context.appType.bodyStrong),
              ),
              AppBadge(
                label: verificationLabel(context, v.status),
                kind: _badgeKind(v.status),
              ),
            ],
          ),
          UserText(
            '${item.person.displayName} · @${item.person.username}',
            style: muted,
          ),
          for (final fact in facts) UserText(fact, style: muted),
          if (item.detail.about.isNotEmpty)
            UserText(item.detail.about, style: context.appType.body),
          if (v.evidenceUrl.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Button(
                label: l10n.staffEvidenceLink,
                kind: ButtonKind.secondary,
                size: ButtonSize.sm,
                onPressed: () => unawaited(
                  launchUrl(
                    Uri.parse(v.evidenceUrl),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
            ),
          if (v.evidenceNote.isNotEmpty)
            UserText(l10n.staffEvidenceNote(v.evidenceNote), style: muted)
          else if (v.evidenceUrl.isEmpty)
            Text(l10n.staffEvidenceNone, style: muted),
          if (v.decisionNote.isNotEmpty)
            UserText(l10n.staffDecisionNote(v.decisionNote), style: muted),
          if (v.status == VerificationStatus.pending)
            Row(
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Button(
                  label: l10n.pressApprove,
                  size: ButtonSize.sm,
                  onPressed: onApprove,
                ),
                Button(
                  label: l10n.staffReject,
                  kind: ButtonKind.secondary,
                  size: ButtonSize.sm,
                  onPressed: onReject,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// One queue item while it loads: the name beside its badge, the person, two
/// fact lines, the evidence note and the Approve and Reject buttons.
class _QueueItemSkeleton extends StatelessWidget {
  const _QueueItemSkeleton();

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Row(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Expanded(
                child: SkeletonTextBar(style: type.bodyStrong, width: 180),
              ),
              const Skeleton.block(width: 72, height: 24, radius: 12),
            ],
          ),
          SkeletonTextBar(style: type.body, width: 200),
          SkeletonTextBar(style: type.body),
          SkeletonTextBar(style: type.body, width: 160),
          SkeletonTextBar(style: type.body, width: 140),
          const Row(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              SkeletonButton(size: ButtonSize.sm, width: 96),
              SkeletonButton(size: ButtonSize.sm, width: 96),
            ],
          ),
        ],
      ),
    );
  }
}

/// The reason a staff member gives for turning an account down; pops the
/// note, and cannot be sent empty.
class _RejectForm extends StatefulWidget {
  const _RejectForm();

  @override
  State<_RejectForm> createState() => _RejectFormState();
}

class _RejectFormState extends State<_RejectForm> {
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
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        AppTextField(
          label: l10n.staffRejectNote,
          hintText: l10n.staffRejectNoteHint,
          controller: _note,
          minLines: 3,
          maxLines: 5,
          maxLength: 500,
        ),
        ListenableBuilder(
          listenable: _note,
          builder: (context, _) => Button(
            label: l10n.staffRejectSend,
            expand: true,
            onPressed: _note.text.trim().isEmpty
                ? null
                : () => Navigator.of(context).pop(_note.text.trim()),
          ),
        ),
      ],
    );
  }
}
