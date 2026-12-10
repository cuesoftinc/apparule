import 'dart:async';
import 'dart:convert';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/capture_option_card.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/body/presentation/your_body_screen.dart';
import 'package:apparule/src/features/measurements/data/capture_draft_store.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_share.dart';
import 'package:apparule/src/features/measurements/domain/swaves_paste.dart';
import 'package:apparule/src/features/measurements/presentation/capture_launcher.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/measurement_edit_sheet.dart';
import 'package:apparule/src/features/measurements/presentation/measurements_view.dart';
import 'package:apparule/src/features/measurements/presentation/vault_actions.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// C7, the measurement vault, in the Figma `Measurements` layout (27:293):
/// the freshness eyebrow and read-out, one Measurement Row per metric (tap
/// opens that metric's history sheet, the pencil corrects the latest value),
/// the consent note with the rights links, and Retake and Share pinned
/// below. History in the header opens the session list.
class VaultScreen extends ConsumerWidget {
  const VaultScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(vaultViewModelProvider);

    Widget page({bool showBack = true}) => Scaffold(
      backgroundColor: context.pageGround,
      body: SafeArea(
        child: switch (state) {
          AsyncData(:final value) => _VaultBody(
            sessions: value,
            showBack: showBack,
          ),
          // Load-error recovery (D47): recovery copy and Retry, never raw
          // error text.
          AsyncError() => const VaultLoadError(),
          _ => VaultSkeleton(showBack: showBack),
        },
      ),
    );
    final scaffold = page();
    // An expanded window draws the 3D body beside the measurements; a
    // medium one (portrait) fills the region with the list alone (C84).
    if (context.windowClass.isCompact) return scaffold;
    if (!context.windowClass.isExpanded) {
      return YouInset(partSide: AppSpaceTokens.s20, child: scaffold);
    }
    // An empty or failed vault has no body to draw: one state across the
    // region, its bar the full width (C84), not two half states.
    final alone = switch (state) {
      AsyncData(:final value) => value.isEmpty,
      AsyncError() => true,
      _ => false,
    };
    if (alone) return YouInset(partSide: AppSpaceTokens.s20, child: scaffold);
    // One back in the window, at the page's start on the 3D body pane; the
    // measurements beside it carry none.
    return SplitPanes(
      primaryWidth: (width) => 429,
      divider: false,
      primary: YourBodyScreen(onBack: () => _goBack(context)),
      secondary: page(showBack: false),
    );
  }
}

/// Back, or the Profile tab when the vault was deep-linked with an empty
/// stack (pages.md C7).
void _goBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    const ProfileRoute().go(context);
  }
}

AppHeader _inlineHeader(BuildContext context) => AppHeader(
  title: context.l10n.vaultTitle,
  onBack: () => _goBack(context),
  backLabel: context.l10n.captureBack,
);

/// The capture the app kept on the phone because its photos were never
/// measured (flows/vault.md §1: "1 unsaved capture"): a chip that opens the
/// capture, which sends the same photos again. Nothing shows without one.
class _UnsavedCapture extends ConsumerStatefulWidget {
  const _UnsavedCapture({this.gapBelow = 0});

  /// Space under the chip, kept only while the chip shows.
  final double gapBelow;

  @override
  ConsumerState<_UnsavedCapture> createState() => _UnsavedCaptureState();
}

class _UnsavedCaptureState extends ConsumerState<_UnsavedCapture> {
  late final CaptureDraftStore _drafts = ref.read(captureDraftStoreProvider);
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    _drafts.revision.addListener(_read);
    unawaited(_read());
  }

  @override
  void dispose() {
    _drafts.revision.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    final pending = await _drafts.read() != null;
    if (mounted && pending != _pending) setState(() => _pending = pending);
  }

  @override
  Widget build(BuildContext context) {
    if (!_pending) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(
        top: AppSpaceTokens.s4,
        bottom: AppSpaceTokens.s4 + widget.gapBelow,
      ),
      child: Center(
        child: AppChip(
          label: context.l10n.vaultUnsavedCapture,
          onPressed: () => unawaited(const CaptureRoute().push<void>(context)),
        ),
      ),
    );
  }
}

/// The C7 load-error state: recovery copy and a Retry that re-derives the
/// list (MI-19: errors land on a recovery state).
class VaultLoadError extends ConsumerWidget {
  const VaultLoadError({this.tab = false, super.key});

  /// The Measure tab's own header, with no back.
  final bool tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return Column(
      children: <Widget>[
        if (tab)
          AppHeader(title: l10n.measureTabTitle)
        else
          _inlineHeader(context),
        Expanded(
          child: YouStatePicture(
            picture: YouStatePictures.body,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpaceTokens.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      l10n.vaultLoadError,
                      textAlign: TextAlign.center,
                      style: typography.body.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpaceTokens.s16),
                    Button(
                      label: l10n.vaultRetry,
                      kind: ButtonKind.secondary,
                      onPressed: () => ref.invalidate(vaultViewModelProvider),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The capture-options sheet, camera or manual entry (MI-13); shared by the
/// Retake button and the empty-vault CTA (D17).
Future<void> showCaptureOptionsSheet(BuildContext context, WidgetRef ref) {
  final l10n = context.l10n;
  return Sheet.show<void>(
    context,
    title: l10n.vaultRetakeSheetTitle,
    child: Builder(
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          CaptureOptionCard(
            mode: CaptureOptionMode.photoUpload,
            onTap: () {
              Navigator.of(sheetContext).pop();
              unawaited(launchCaptureFlow(context, ref));
            },
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          CaptureOptionCard(
            mode: CaptureOptionMode.manualEntry,
            onTap: () {
              Navigator.of(sheetContext).pop();
              unawaited(const ManualEntryRoute().push<void>(context));
            },
          ),
        ],
      ),
    ),
  );
}

/// The loading frame mirrors the loaded layout: the header with its static
/// heading, the read-out block, the unit switch, row blocks and the two
/// 52 px button blocks (MI-19: skeletons, never a bare spinner).
class VaultSkeleton extends StatelessWidget {
  const VaultSkeleton({
    this.showBack = true,
    this.title,
    this.heading,
    super.key,
  });

  /// The header's title and heading; the vault's own when null.
  final String? title;
  final String? heading;

  /// Off where the 3D body pane beside it carries the window's one back.
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Column(
      children: <Widget>[
        AppHeader(
          style: AppHeaderStyle.largeTitle,
          title: title ?? l10n.vaultTitle,
          heading: heading ?? l10n.vaultHeading,
          onBack: showBack ? () => _goBack(context) : null,
          backLabel: l10n.captureBack,
        ),
        // A medium iPad window: the 3D body band's own loading drawing.
        if (!context.windowClass.isCompact && !context.windowClass.isExpanded)
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpaceTokens.s20,
              AppSpaceTokens.s12,
              AppSpaceTokens.s20,
              AppSpaceTokens.s8,
            ),
            child: YourBodyBand(),
          ),
        const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s20,
            vertical: AppSpaceTokens.s8,
          ),
          child: _SkeletonBlock(height: 2),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpaceTokens.s20,
            AppSpaceTokens.s12,
            AppSpaceTokens.s20,
            AppSpaceTokens.s4,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Skeleton.block(width: 101, height: 44, round: true),
          ),
        ),
        const Expanded(
          // The rows run on under the buttons when the band takes the room.
          child: SingleChildScrollView(
            physics: NeverScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
            child: Column(
              children: <Widget>[
                _SkeletonBlock(height: 3),
                _SkeletonBlock(height: 3),
                _SkeletonBlock(height: 3),
                _SkeletonBlock(height: 3),
                _SkeletonBlock(height: 3),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s20,
            vertical: AppSpaceTokens.s8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpaceTokens.s8,
            children: youActions(context, const <Widget>[
              SkeletonButton(),
              SkeletonButton(),
            ]),
          ),
        ),
      ],
    );
  }
}

/// A block of [height] stacked shimmer lines.
class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({required this.height});

  final int height;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
      child: Column(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[for (var i = 0; i < height; i++) const Skeleton()],
      ),
    );
  }
}

/// One metric's latest value and its cross-session history.
typedef MetricEntry = ({
  String name,
  Measurement latest,
  MeasurementSession latestSession,
  List<double> history,
});

/// Folds the session list (newest first) into one row per metric: the latest
/// value, in first-appearance order from the newest session down.
List<MetricEntry> metricsOf(List<MeasurementSession> sessions) {
  final names = <String>[];
  final latest = <String, (Measurement, MeasurementSession)>{};
  final history = <String, List<double>>{};
  for (final session in sessions) {
    for (final measurement in session.measurements) {
      if (!latest.containsKey(measurement.name)) {
        names.add(measurement.name);
        latest[measurement.name] = (measurement, session);
      }
      (history[measurement.name] ??= <double>[]).add(measurement.valueCm);
    }
  }
  return <MetricEntry>[
    for (final name in names)
      (
        name: name,
        latest: latest[name]!.$1,
        latestSession: latest[name]!.$2,
        history: history[name]!.reversed.toList(),
      ),
  ];
}

class _VaultBody extends ConsumerWidget {
  const _VaultBody({required this.sessions, this.showBack = true});

  /// Newest first (repository order).
  final List<MeasurementSession> sessions;

  /// Off where the 3D body pane beside it carries the window's one back.
  final bool showBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    if (sessions.isEmpty) {
      // The empty vault is the EmptyState alone; the capture options live
      // behind its CTA (D17: manual entry is reachable here too).
      return Column(
        children: <Widget>[
          _inlineHeader(context),
          const _UnsavedCapture(),
          Expanded(
            child: YouStatePicture(
              picture: YouStatePictures.body,
              child: EmptyStateBody(
                kind: EmptyStateKind.vault,
                onCta: () => unawaited(showCaptureOptionsSheet(context, ref)),
              ),
            ),
          ),
        ],
      );
    }

    final now = ref.watch(clockProvider)();
    final profileTemplate = ref.watch(manualTemplateProvider).value;
    final metrics = metricsOf(sessions);
    final newest = sessions.first;
    final days = now.difference(newest.createdAt).inDays;
    // MI-11 ladder: fresh under 30 days, aging to 90, stale after.
    final stateLabel = days < 30
        ? l10n.vaultFreshnessFresh
        : days <= 90
        ? l10n.vaultFreshnessAging
        : l10n.vaultFreshnessStale;

    // A medium iPad window (portrait) has no room for the 3D body pane
    // beside the list: the body is the list's top band instead (C84).
    final window = context.windowClass;
    final bodyBand = !window.isCompact && !window.isExpanded;
    return MeasurementsView(
      top: bodyBand
          ? const Padding(
              padding: EdgeInsets.only(
                top: AppSpaceTokens.s12,
                bottom: AppSpaceTokens.s8,
              ),
              child: YourBodyBand(),
            )
          : null,
      title: l10n.vaultTitle,
      eyebrow: days < 1 ? l10n.vaultEyebrowToday : l10n.vaultEyebrowDays(days),
      heading: l10n.vaultHeading,
      trailingLabel: l10n.vaultHistory,
      onTrailing: () => unawaited(showSessionsSheet(context)),
      onBack: showBack ? () => _goBack(context) : null,
      readout: measurementsStatus(
        context,
        measurements: <Measurement>[
          for (final metric in metrics) metric.latest,
        ],
        settled: (
          fit: days < 30 ? AppFit.fits : AppFit.tight,
          title: stateLabel,
          detail: days < 1
              ? l10n.vaultReadoutDetailToday(metrics.length)
              : l10n.vaultReadoutDetail(days, metrics.length),
        ),
      ),
      entries: <MeasurementEntry>[
        for (final metric in metrics)
          (
            name: metric.name,
            valueCm: metric.latest.valueCm,
            verify: needsVerify(metric.latest),
            onTap: () => unawaited(
              showMeasurementEditSheet(
                context,
                name: metric.name,
                valueCm: metric.latest.valueCm,
                history: metric.history,
                onSave: (value) => ref
                    .read(vaultActionsProvider.notifier)
                    .correctMeasurement(
                      sessionId: metric.latestSession.id,
                      name: metric.name,
                      valueCm: value,
                    ),
              ),
            ),
          ),
      ],
      // Consent and retention notice with the B4 rights links, both
      // resolving at the B7 Account & data screen.
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            l10n.vaultConsentNote,
            style: typography.caption.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          Wrap(
            spacing: AppSpaceTokens.s4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              _RightsLink(
                label: l10n.vaultDownloadData,
                onTap: () => const AccountDataRoute().push<void>(context),
              ),
              Text(
                '·',
                style: typography.body.copyWith(color: colors.textSecondary),
              ),
              _RightsLink(
                label: l10n.vaultDeleteAll,
                onTap: () => const AccountDataRoute().push<void>(context),
              ),
            ],
          ),
        ],
      ),
      actionsBuilder: (unit) {
        final latestValues = <Measurement>[for (final m in metrics) m.latest];
        final swavesText = swavesPasteText(
          latestValues,
          unit: unit,
          template: profileTemplate,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const _UnsavedCapture(gapBelow: AppSpaceTokens.s8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpaceTokens.s8,
              // An iPad window: one line at the end, each at its designed size.
              children: youActions(context, <Widget>[
                Button(
                  label: l10n.vaultRetake,
                  expand: true,
                  onPressed: () =>
                      unawaited(showCaptureOptionsSheet(context, ref)),
                ),
                // R9: the values as Swaves' paste reader reads them, in the
                // unit on screen.
                if (swavesText.isNotEmpty)
                  Button(
                    label: l10n.vaultCopyForSwaves,
                    kind: ButtonKind.secondary,
                    expand: true,
                    onPressed: () =>
                        unawaited(copyForSwaves(context, swavesText)),
                  ),
                // A-11: share the latest values; a deliberate tap, nothing
                // shares body data by default.
                Button(
                  label: l10n.vaultShare,
                  kind: ButtonKind.secondary,
                  expand: true,
                  onPressed: () => unawaited(
                    shareMeasurements(
                      context,
                      ref,
                      newest: newest,
                      latestValues: latestValues,
                      swavesText: swavesText,
                    ),
                  ),
                ),
              ]),
            ),
          ],
        );
      },
    );
  }
}

Future<void> showSessionsSheet(BuildContext context) {
  return Sheet.show<void>(
    context,
    title: context.l10n.vaultSessionsTitle,
    child: const _SessionsSheet(),
  );
}

/// Puts the Swaves paste text on the clipboard and says so.
Future<void> copyForSwaves(BuildContext context, String text) async {
  final messenger = ScaffoldMessenger.of(context);
  final copied = context.l10n.vaultCopiedForSwaves;
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    showAppToastOn(messenger, copied, kind: ToastKind.success);
  }
}

/// Share options sheet offering Text, PDF, and CSV; the text is the one
/// Swaves reads, the plain lines when it matches no Swaves field.
Future<void> shareMeasurements(
  BuildContext context,
  WidgetRef ref, {
  required MeasurementSession newest,
  required List<Measurement> latestValues,
  required String swavesText,
}) async {
  final l10n = context.l10n;
  final format = await Sheet.show<_ShareFormat>(
    context,
    title: l10n.vaultShareSheetTitle,
    child: const _ShareOptionsSheet(),
  );
  if (format == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  final origin = shareOrigin(context);
  final copied = l10n.vaultShareCopied;
  final repository = ref.read(measurementRepositoryProvider);
  final dateStr = newest.createdAt.toIso8601String().split('T').first;

  switch (format) {
    case _ShareFormat.text:
      final text = swavesText.isNotEmpty
          ? swavesText
          : measurementsShareText(latestValues);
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
    case _ShareFormat.pdf:
      final fileName = 'apparule-session-$dateStr.pdf';
      try {
        final bytes = await repository.exportSessionPdf(newest.id);
        final file = XFile.fromData(
          bytes,
          mimeType: 'application/pdf',
          name: fileName,
        );
        await SharePlus.instance.share(
          ShareParams(
            files: <XFile>[file],
            fileNameOverrides: <String>[fileName],
            sharePositionOrigin: origin,
          ),
        );
      } on Object {
        final text = swavesText.isNotEmpty
            ? swavesText
            : measurementsShareText(latestValues);
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) {
          showAppToastOn(messenger, copied, kind: ToastKind.success);
        }
      }
    case _ShareFormat.csv:
      final fileName = 'apparule-session-$dateStr.csv';
      try {
        final csv = await repository.exportSessionCsv(newest.id);
        final file = XFile.fromData(
          utf8.encode(csv),
          mimeType: 'text/csv',
          name: fileName,
        );
        await SharePlus.instance.share(
          ShareParams(
            files: <XFile>[file],
            fileNameOverrides: <String>[fileName],
            sharePositionOrigin: origin,
          ),
        );
      } on Object {
        final csv = await repository.exportSessionCsv(newest.id);
        await Clipboard.setData(ClipboardData(text: csv));
        if (context.mounted) {
          showAppToastOn(
            messenger,
            l10n.vaultExportedToast,
            kind: ToastKind.success,
          );
        }
      }
  }
}

/// The header's History action: every session, newest first, each
/// exportable and deletable.
class _SessionsSheet extends ConsumerWidget {
  const _SessionsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sessions =
        ref.watch(vaultViewModelProvider).value ?? const <MeasurementSession>[];

    if (sessions.isEmpty) return const _ClosingSheet();

    String method(MeasurementSession s) =>
        s.isManual ? l10n.vaultSessionManual : l10n.vaultSessionScan;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final session in sessions)
          _SessionRow(
            session: session,
            subtitle:
                '${method(session)} · '
                '${l10n.vaultSessionCount(session.measurements.length)}',
          ),
      ],
    );
  }
}

/// Deleting the last row empties a sheet: it closes itself.
class _ClosingSheet extends StatelessWidget {
  const _ClosingSheet();

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) unawaited(Navigator.of(context).maybePop());
    });
    return const SizedBox.shrink();
  }
}

/// A session line: date, [subtitle], Export session and Delete session.
class _SessionRow extends ConsumerWidget {
  const _SessionRow({required this.session, required this.subtitle});

  final MeasurementSession session;
  final String subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s20,
        vertical: AppSpaceTokens.s6,
      ),
      child: Row(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  formatMonthDayYear(session.createdAt),
                  style: typography.bodyStrong.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: typography.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          // Per-session export (D50, F2-9): PDF or CSV, handed to the
          // system share sheet.
          AppIconButton(
            icon: LucideIcons.download,
            size: AppIconButtonSize.s,
            semanticLabel: l10n.vaultExportSession,
            onPressed: () => unawaited(_exportSession(context, ref, session)),
          ),
          AppIconButton(
            icon: LucideIcons.trash2,
            size: AppIconButtonSize.s,
            iconColor: colors.stateDanger,
            semanticLabel: l10n.vaultDeleteSession,
            onPressed: () =>
                unawaited(_deleteSession(context, ref, session.id)),
          ),
        ],
      ),
    );
  }
}

/// Delete through the VaultActions façade inside `runAction` (D48 +
/// D16): success lands the "Session deleted" toast, failure the shared
/// rollback toast — never silent either way.
Future<void> _deleteSession(
  BuildContext context,
  WidgetRef ref,
  String sessionId,
) async {
  final l10n = context.l10n;
  final ok = await runAction(
    context,
    () => ref.read(vaultActionsProvider.notifier).deleteSession(sessionId),
  );
  if (ok && context.mounted) {
    showAppToast(context, l10n.vaultSessionDeleted, kind: ToastKind.success);
  }
}

Future<void> _exportSession(
  BuildContext context,
  WidgetRef ref,
  MeasurementSession session,
) async {
  final l10n = context.l10n;
  final format = await Sheet.show<_ExportFormat>(
    context,
    title: l10n.vaultExportSheetTitle,
    child: const _ExportOptionsSheet(),
  );
  if (format == null || !context.mounted) return;
  await _export(context, ref, session, format);
}

Future<void> _export(
  BuildContext context,
  WidgetRef ref,
  MeasurementSession session,
  _ExportFormat format,
) async {
  final l10n = context.l10n;
  final origin = shareOrigin(context);
  final repository = ref.read(measurementRepositoryProvider);
  await runAction(context, () async {
    final dateStr = session.createdAt.toIso8601String().split('T').first;
    final XFile file;
    final String fileName;
    switch (format) {
      case _ExportFormat.pdf:
        final bytes = await repository.exportSessionPdf(session.id);
        fileName = 'apparule-session-$dateStr.pdf';
        file = XFile.fromData(
          bytes,
          mimeType: 'application/pdf',
          name: fileName,
        );
      case _ExportFormat.csv:
        final csv = await repository.exportSessionCsv(session.id);
        fileName = 'apparule-session-$dateStr.csv';
        file = XFile.fromData(
          utf8.encode(csv),
          mimeType: 'text/csv',
          name: fileName,
        );
    }
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[file],
          fileNameOverrides: <String>[fileName],
          sharePositionOrigin: origin,
        ),
      );
    } on Object {
      if (format == _ExportFormat.csv) {
        final csv = await repository.exportSessionCsv(session.id);
        await Clipboard.setData(ClipboardData(text: csv));
        if (context.mounted) {
          showAppToast(
            context,
            l10n.vaultExportedToast,
            kind: ToastKind.success,
          );
        }
      }
    }
  });
}

enum _ShareFormat { text, pdf, csv }

class _ShareOptionsSheet extends StatelessWidget {
  const _ShareOptionsSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _ExportOptionRow(
          label: l10n.vaultShareText,
          icon: LucideIcons.messageSquare,
          onTap: () => Navigator.of(context).pop(_ShareFormat.text),
        ),
        _ExportOptionRow(
          label: l10n.vaultExportPdf,
          icon: LucideIcons.fileText,
          onTap: () => Navigator.of(context).pop(_ShareFormat.pdf),
        ),
        _ExportOptionRow(
          label: l10n.vaultExportCsv,
          icon: LucideIcons.fileSpreadsheet,
          onTap: () => Navigator.of(context).pop(_ShareFormat.csv),
        ),
      ],
    );
  }
}

enum _ExportFormat { pdf, csv }

class _ExportOptionsSheet extends StatelessWidget {
  const _ExportOptionsSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _ExportOptionRow(
          label: l10n.vaultExportPdf,
          icon: LucideIcons.fileText,
          onTap: () => Navigator.of(context).pop(_ExportFormat.pdf),
        ),
        _ExportOptionRow(
          label: l10n.vaultExportCsv,
          icon: LucideIcons.fileSpreadsheet,
          onTap: () => Navigator.of(context).pop(_ExportFormat.csv),
        ),
      ],
    );
  }
}

class _ExportOptionRow extends StatelessWidget {
  const _ExportOptionRow({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(radii.md);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s8),
      child: AppPressable(
        onPressed: onTap,
        semanticLabel: label,
        excludeSemantics: true,
        builder: (context, state) => Stack(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s12,
                vertical: AppSpaceTokens.s14,
              ),
              child: Row(
                spacing: AppSpaceTokens.s12,
                children: <Widget>[
                  Icon(icon, size: 20, color: colors.textPrimary),
                  Expanded(
                    child: Text(
                      label,
                      style: typography.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
            ...appControlOverlays(context, state, radius: radius),
          ],
        ),
      ),
    );
  }
}

class _RightsLink extends StatelessWidget {
  const _RightsLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return AppPressable(
      onPressed: onTap,
      semanticLabel: label,
      excludeSemantics: true,
      builder: (context, state) => appDim(
        state,
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s6),
          child: Text(
            label,
            style: typography.bodyStrong.copyWith(color: colors.accentPressed),
          ),
        ),
      ),
    );
  }
}
