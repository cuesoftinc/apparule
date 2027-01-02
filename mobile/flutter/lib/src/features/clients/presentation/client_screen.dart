import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/confirm_sheet.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/clients/presentation/ask_consent_sheet.dart';
import 'package:apparule/src/features/clients/presentation/client_book_providers.dart';
import 'package:apparule/src/features/clients/presentation/client_form_sheet.dart';
import 'package:apparule/src/features/clients/presentation/client_widgets.dart';
import 'package:apparule/src/features/clients/presentation/send_copy_sheet.dart';
import 'package:apparule/src/features/clients/presentation/share_sheets.dart';
import 'package:apparule/src/features/measurements/data/capture_guide_flag.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_share.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/features/measurements/domain/swaves_paste.dart';
import 'package:apparule/src/features/measurements/presentation/icon_action_row.dart';
import 'package:apparule/src/features/measurements/presentation/measurements_skeleton.dart';
import 'package:apparule/src/features/measurements/presentation/measurements_view.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// One client of the book (R21): who they are, their newest measurements in
/// cm or in with Copy for Swaves and Share (R9), how they were measured
/// (shared from the client's account, typed by hand, or two photos taken on
/// their behalf with height and optional weight, R38), the history of every
/// session, and the client's orders with this designer.
class ClientScreen extends ConsumerWidget {
  const ClientScreen({required this.clientId, super.key});

  final String clientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final detail = ref.watch(clientDetailProvider(clientId));
    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        const ClientBookRoute().go(context);
      }
    }

    return detail.when(
      data: (d) => _ClientBody(detail: d, onBack: back),
      error: (error, _) => Scaffold(
        backgroundColor: context.pageGround,
        body: SafeArea(
          child: isNotFound(error)
              ? NotFoundState(
                  kind: EmptyStateKind.clientNotFound,
                  onBack: back,
                )
              : Center(
                  child: StateMessage.loadFailed(
                    context,
                    message: l10n.clientDetailError,
                    onRetry: () =>
                        ref.invalidate(clientDetailProvider(clientId)),
                  ),
                ),
        ),
      ),
      loading: () => Scaffold(
        backgroundColor: context.pageGround,
        body: SafeArea(
          child: YouInset(
            child: MeasurementsSkeleton(
              title: '\u00A0',
              heading: '\u00A0',
              onBack: back,
              top: const ClientCardSkeleton(),
            ),
          ),
        ),
      ),
    );
  }
}

class _ClientBody extends ConsumerWidget {
  const _ClientBody({required this.detail, required this.onBack});

  final ClientDetail detail;
  final VoidCallback onBack;

  Client get client => detail.client;

  void _reload(WidgetRef ref) {
    ref
      ..invalidate(clientDetailProvider(client.id))
      ..invalidate(clientListProvider);
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final input = await showClientFormSheet(
      context,
      title: context.l10n.clientEditTitle,
      actionLabel: context.l10n.clientSaveAction,
      initial: client,
    );
    if (input == null) return;
    await ref.read(clientBookRepositoryProvider).update(client.id, input);
    _reload(ref);
  }

  Future<void> _measure(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final route = await Sheet.show<_MeasureWay>(
      context,
      title: l10n.clientTakeMeasurements,
      child: const _MeasureWays(),
    );
    if (route == null || !context.mounted) return;
    final template = client.template ?? MeasurementTemplate.women;
    final target = ref.read(clientTargetProvider.notifier);
    switch (route) {
      case _MeasureWay.tape:
        target.set(
          ClientTarget(
            clientId: client.id,
            name: client.name,
            template: template,
          ),
        );
        await const ManualEntryRoute().push<void>(context);
      case _MeasureWay.photos:
        target.set(
          ClientTarget(
            clientId: client.id,
            name: client.name,
            template: template,
          ),
        );
        final seen = await ref.read(captureGuideFlagProvider.future);
        if (!context.mounted) return;
        if (seen) {
          await const CaptureRoute().push<void>(context);
        } else {
          await const CaptureGuideRoute().push<void>(context);
        }
    }
    target.set(null);
    _reload(ref);
  }

  Future<void> _share(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final username = await showShareRequestSheet(
      context,
      clientName: client.name,
    );
    if (username == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(clientBookRepositoryProvider)
          .requestShare(client.id, username);
      _reload(ref);
      showAppToastOn(messenger, l10n.clientShareSent, kind: ToastKind.success);
    } on Object catch (error) {
      showAppToastOn(
        messenger,
        apiErrorCode(error) == 'validation_failed'
            ? l10n.clientShareNoAccount
            : l10n.clientActionFailed,
        kind: ToastKind.error,
      );
    }
  }

  Future<void> _askConsent(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final template = client.template ?? MeasurementTemplate.women;
    final measures = <String>[
      for (final spec in kManualTemplates[template]!) spec.name,
    ];
    final confirmed = await showAskConsentSheet(
      context,
      clientName: client.name,
      contact: client.contact,
      measures: measures,
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(clientBookRepositoryProvider)
          .askConsent(client.id, measures);
      _reload(ref);
      showAppToastOn(
        messenger,
        l10n.clientConsentSent,
        kind: ToastKind.success,
      );
    } on Object {
      showAppToastOn(
        messenger,
        l10n.clientConsentFailed,
        kind: ToastKind.error,
      );
    }
  }

  Future<void> _cancelConsent(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(clientBookRepositoryProvider).cancelConsent(client.id);
      _reload(ref);
      showAppToastOn(
        messenger,
        l10n.clientConsentCancelled,
        kind: ToastKind.success,
      );
    } on Object {
      showAppToastOn(
        messenger,
        l10n.clientActionFailed,
        kind: ToastKind.error,
      );
    }
  }

  Future<void> _sendCopy(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final confirmed = await showSendCopySheet(
      context,
      clientName: client.name,
      contact: client.contact,
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(clientBookRepositoryProvider).sendCopy(client.id);
      showAppToastOn(messenger, l10n.clientCopySent, kind: ToastKind.success);
    } on Object {
      showAppToastOn(messenger, l10n.clientCopyFailed, kind: ToastKind.error);
    }
  }

  Future<void> _stopSharingCopies(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final confirmed = await showConfirmSheet(
      context,
      title: l10n.clientCopyStopSharingTitle,
      body: l10n.clientCopyStopSharingBody(client.name),
      confirmLabel: l10n.clientCopyStopSharing,
      cancelLabel: l10n.clientKeep,
    );
    if (!confirmed || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(clientBookRepositoryProvider).revokeCopies(client.id);
      showAppToastOn(
        messenger,
        l10n.clientCopySharingStopped,
        kind: ToastKind.success,
      );
    } on Object {
      showAppToastOn(
        messenger,
        l10n.clientCopyStopSharingFailed,
        kind: ToastKind.error,
      );
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final confirmed = await showConfirmSheet(
      context,
      title: l10n.clientDeleteTitle,
      body: l10n.clientDeleteBody(client.name),
      confirmLabel: l10n.clientDelete,
      cancelLabel: l10n.clientKeep,
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(clientBookRepositoryProvider).remove(client.id);
    ref.invalidate(clientListProvider);
    if (context.mounted) onBack();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final template = client.template ?? MeasurementTemplate.women;
    final byName = <String, Measurement>{
      for (final m in detail.latest) m.name: m,
    };
    final entries = <MeasurementEntry>[
      for (final spec in kManualTemplates[template]!)
        if (byName[spec.name] case final m?)
          (
            name: m.name,
            valueCm: m.valueCm,
            verify: m.lessCertain,
            onTap: null,
          ),
    ];
    final latestValues = <Measurement>[...byName.values];

    Future<void> copyForSwaves(String text) async {
      final messenger = ScaffoldMessenger.of(context);
      final copied = l10n.vaultCopiedForSwaves;
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) {
        showAppToastOn(messenger, copied, kind: ToastKind.success);
      }
    }

    Future<void> share(String swaves) async {
      final messenger = ScaffoldMessenger.of(context);
      final origin = shareOrigin(context);
      final copied = l10n.vaultShareCopied;
      final text = swaves.isNotEmpty
          ? swaves
          : measurementsShareText(latestValues, l10n);
      try {
        await SharePlus.instance.share(
          ShareParams(text: text, sharePositionOrigin: origin),
        );
      } on Object {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) {
          showAppToastOn(messenger, copied, kind: ToastKind.success);
        }
      }
    }

    return Scaffold(
      backgroundColor: context.pageGround,
      body: SafeArea(
        child: YouInset(
          child: MeasurementsView(
            title: client.name,
            heading: client.name,
            onBack: onBack,
            trailingLabel: l10n.clientEditTitle,
            onTrailing: () => unawaited(_edit(context, ref)),
            top: _ClientCard(
              client: client,
              onDelete: () => unawaited(_delete(context, ref)),
            ),
            entries: entries,
            fromPhoto: latestValues.any((m) => m.source == 'pipeline'),
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (entries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpaceTokens.s16),
                    child: Text(
                      l10n.clientHistoryEmpty,
                      style: type.body.copyWith(color: colors.textSecondary),
                    ),
                  ),
                AppSectionHead(l10n.clientHistorySection),
                for (final session in detail.sessions)
                  _SessionRow(
                    session: session,
                    onDelete: session.fromClient
                        ? null
                        : () => unawaited(
                            _deleteSession(context, ref, session.id),
                          ),
                  ),
                if (!client.linked) ...<Widget>[
                  AppSectionHead(l10n.clientConsentTitle),
                  _ConsentCard(
                    client: client,
                    onAsk: () => unawaited(_askConsent(context, ref)),
                    onCancel: () => unawaited(_cancelConsent(context, ref)),
                  ),
                ],
                AppSectionHead(l10n.clientAccountSection),
                _SharingCard(
                  client: client,
                  onAsk: () => unawaited(_share(context, ref)),
                  onStop: () => unawaited(_stop(ref)),
                ),
                AppSectionHead(l10n.clientOrdersSection),
                if (detail.orders.isEmpty)
                  Text(
                    client.linked
                        ? l10n.clientOrdersEmptyLinked
                        : l10n.clientOrdersEmptyUnlinked,
                    style: type.body.copyWith(color: colors.textSecondary),
                  )
                else
                  for (final order in detail.orders)
                    AppFlatRow(
                      title: order.caption.isEmpty
                          ? order.orderNumber
                          : order.caption,
                      detail: '${order.orderNumber} · ${_status(order.status)}',
                      onPressed: () => unawaited(
                        OrderDetailRoute(id: order.id).push<void>(context),
                      ),
                    ),
              ],
            ),
            actionsBuilder: (unit) {
              final swaves = swavesPasteText(
                latestValues,
                unit: unit,
                l10n: l10n,
                template: template,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpaceTokens.s12,
                children: <Widget>[
                  IconActionRow(
                    actions: <IconAction>[
                      (
                        icon: AppIcons.camera,
                        label: entries.isEmpty
                            ? l10n.clientTakeMeasurements
                            : l10n.clientMeasureAgain,
                        onPressed: client.awaitsConsent
                            ? null
                            : () => unawaited(_measure(context, ref)),
                      ),
                      if (swaves.isNotEmpty)
                        (
                          icon: AppIcons.copy,
                          label: l10n.vaultCopyForSwaves,
                          onPressed: () => unawaited(copyForSwaves(swaves)),
                        ),
                      if (swaves.isNotEmpty)
                        (
                          icon: AppIcons.share,
                          label: l10n.vaultShare,
                          onPressed: () => unawaited(share(swaves)),
                        ),
                      if (swaves.isNotEmpty)
                        (
                          icon: AppIcons.mail,
                          label: l10n.clientCopySend,
                          onPressed: client.awaitsConsent
                              ? null
                              : () => unawaited(_sendCopy(context, ref)),
                        ),
                      if (swaves.isNotEmpty)
                        (
                          icon: AppIcons.block,
                          label: l10n.clientCopyStopSharing,
                          onPressed: () =>
                              unawaited(_stopSharingCopies(context, ref)),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _stop(WidgetRef ref) async {
    await ref.read(clientBookRepositoryProvider).stopShare(client.id);
    _reload(ref);
  }

  Future<void> _deleteSession(
    BuildContext context,
    WidgetRef ref,
    String id,
  ) async {
    await ref.read(measurementRepositoryProvider).deleteSession(id);
    _reload(ref);
  }

  static String _status(String status) => status.isEmpty
      ? status
      : status[0].toUpperCase() + status.substring(1).replaceAll('_', ' ');
}

class _ClientCard extends StatelessWidget {
  const _ClientCard({required this.client, required this.onDelete});

  final Client client;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s8,
        AppSpaceTokens.s20,
        AppSpaceTokens.s8,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: colors.lineHairline),
          borderRadius: BorderRadius.circular(context.appRadii.md),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpaceTokens.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              PersonRow(
                name: client.contact.trim().isEmpty
                    ? l10n.clientNoContact
                    : client.contact,
                avatarName: client.name,
                meta:
                    '${clientMeasuredLine(context, client)} · '
                    '${l10n.clientOrdersCount(client.orderCount)}',
                avatarSize: AvatarSize.s56,
                horizontalInset: 0,
                trailing: AppIconButton(
                  icon: AppIcons.trash,
                  semanticLabel: l10n.clientDelete,
                  onPressed: onDelete,
                ),
              ),
              if (client.notes.trim().isNotEmpty)
                Text(
                  client.notes,
                  style: type.body.copyWith(color: colors.textSecondary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.session, required this.onDelete});

  final ClientSession session;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final date = session.createdAt.toLocal();
    final when = DateFormat(
      'd MMM y',
      Localizations.localeOf(context).toString(),
    ).format(date);
    final source = session.fromClient
        ? l10n.clientSourceShared
        : session.isManual
        ? l10n.clientSourceTyped
        : l10n.clientSourcePhotos;
    final body = <String>[
      l10n.clientMeasuresCount(session.measurements.length),
      if (session.inputHeightCm case final h?) formatCm(h),
      if (session.inputWeightKg case final w?)
        '${w.toStringAsFixed(1)} ${l10n.weightUnitKg}',
      if (session.status == SessionStatus.pendingSave) l10n.clientNotSaved,
    ].join(' · ');
    return AppFlatRow.trailing(
      title: '$when · $source',
      detail: body,
      extra: session.lessAccurate
          ? Text(
              l10n.clientLessAccurate,
              style: type.caption.copyWith(color: colors.stateTight),
            )
          : null,
      divider: true,
      inset: 0,
      trailing: onDelete == null
          ? const SizedBox.shrink()
          : AppIconButton(
              semanticLabel: l10n.clientDelete,
              onPressed: onDelete,
              icon: AppIcons.trash,
              style: AppIconButtonStyle.bare,
              iconColor: colors.textSecondary,
            ),
    );
  }
}

class _SharingCard extends StatelessWidget {
  const _SharingCard({
    required this.client,
    required this.onAsk,
    required this.onStop,
  });

  final Client client;
  final VoidCallback onAsk;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final share = client.share;
    final active = share?.status == ShareStatus.active;
    final pending = share?.status == ShareStatus.pending;
    final handle = share == null ? '' : '@${share.username}';
    final line = active
        ? l10n.clientShareActive(handle)
        : pending
        ? (share!.requestedByDesigner
              ? l10n.clientSharePendingOut(handle)
              : l10n.clientShareStopped(handle))
        : share != null
        ? l10n.clientShareStopped(handle)
        : l10n.clientShareNone;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(context.appRadii.md),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpaceTokens.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Text(line, style: type.body.copyWith(color: colors.textSecondary)),
            if (active || pending)
              Button(
                label: active ? l10n.clientShareStop : l10n.clientShareCancel,
                kind: ButtonKind.secondary,
                size: ButtonSize.sm,
                onPressed: onStop,
              )
            else
              Button(
                label: l10n.clientShareAsk,
                kind: ButtonKind.secondary,
                size: ButtonSize.sm,
                onPressed: onAsk,
              ),
          ],
        ),
      ),
    );
  }
}

/// Consent by link (B11): what the customer last answered, or how to ask.
class _ConsentCard extends StatelessWidget {
  const _ConsentCard({
    required this.client,
    required this.onAsk,
    required this.onCancel,
  });

  final Client client;
  final VoidCallback onAsk;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final consent = client.consent;
    String day(DateTime? at) => at == null ? '' : formatDayMonth(at);
    final name = client.name;
    final line = switch (consent?.state) {
      null => l10n.clientConsentNone(name),
      ConsentState.pending => l10n.clientConsentPending(
        name,
        day(consent!.expiresAt),
      ),
      ConsentState.granted =>
        consent!.answeredByParent
            ? l10n.clientConsentGrantedParent(name, day(consent.decidedAt))
            : l10n.clientConsentGranted(name, day(consent.decidedAt)),
      ConsentState.declined => l10n.clientConsentDeclined(
        name,
        day(consent!.decidedAt),
      ),
      ConsentState.withdrawn => l10n.clientConsentWithdrawn(
        name,
        day(consent!.withdrawnAt ?? consent.decidedAt),
      ),
      ConsentState.expired => l10n.clientConsentExpired(name),
      ConsentState.suspended => l10n.clientConsentSuspended(name),
      ConsentState.needsAgreement => l10n.clientConsentNeedsAgreement(name),
    };
    final state = consent?.state;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(context.appRadii.md),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpaceTokens.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Text(line, style: type.body.copyWith(color: colors.textSecondary)),
            if (consent?.askAgainAfter case final until?)
              Text(
                l10n.clientConsentAskAfter(formatDayMonth(until)),
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
            if (state == ConsentState.pending)
              Text(
                l10n.clientConsentRequired(name),
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
            if (state == ConsentState.pending)
              Button(
                label: l10n.clientConsentCancel,
                kind: ButtonKind.secondary,
                size: ButtonSize.sm,
                onPressed: onCancel,
              )
            else if (state != ConsentState.granted &&
                state != ConsentState.suspended &&
                consent?.askAgainAfter == null)
              Button(
                label: state == null
                    ? l10n.clientConsentAsk
                    : l10n.clientConsentAskAgain,
                kind: ButtonKind.secondary,
                size: ButtonSize.sm,
                onPressed: onAsk,
              ),
          ],
        ),
      ),
    );
  }
}

enum _MeasureWay { tape, photos }

class _MeasureWays extends StatelessWidget {
  const _MeasureWays();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        AppFlatRow(
          icon: AppIcons.camera,
          title: l10n.clientMeasurePhotos,
          detail: l10n.clientMeasurePhotosMeta,
          onPressed: () => Navigator.of(context).pop(_MeasureWay.photos),
        ),
        AppFlatRow(
          icon: AppIcons.ruler,
          title: l10n.clientMeasureTape,
          detail: l10n.clientMeasureTapeMeta,
          onPressed: () => Navigator.of(context).pop(_MeasureWay.tape),
        ),
      ],
    );
  }
}

/// The loading card: the loaded card's own frame, avatar, contact line and
/// measured line, and delete button slot (R35).
class ClientCardSkeleton extends StatelessWidget {
  const ClientCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s8,
        AppSpaceTokens.s20,
        AppSpaceTokens.s8,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: context.appColors.lineHairline),
          borderRadius: BorderRadius.circular(context.appRadii.md),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpaceTokens.s16),
          child: Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              const Skeleton.block(width: 56, height: 56, round: true),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SkeletonText(style: type.body, width: 160),
                    SkeletonText(style: type.caption, width: 110),
                  ],
                ),
              ),
              const Skeleton.block(width: 40, height: 40, round: true),
            ],
          ),
        ),
      ),
    );
  }
}
