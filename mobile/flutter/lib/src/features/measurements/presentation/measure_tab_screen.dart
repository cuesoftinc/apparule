import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/presentation/body_3d.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/swaves_paste.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/measure_body_panel.dart';
import 'package:apparule/src/features/measurements/presentation/measurements_view.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/features/profile/data/measurement_unit_provider.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// R13: the slot for the person's own body. The default mounts the
/// [MeasureBodyPanel] on every width: the photo-realistic portrait first
/// where one is offered, with [Body3D] one tap away (and alone where it is
/// not); an override can draw another widget, or null to draw nothing and
/// keep no space.
final Provider<Widget? Function(BuildContext)> measureBodySlotProvider =
    Provider<Widget? Function(BuildContext)>(
      (ref) =>
          (context) => const MeasureBodyPanel(
            threeD: MeasureBody3D(),
            heightOf: measureBodyHeight,
          ),
    );

/// The surface [Body3D] draws on in the Measure tab; tests swap it.
final Provider<BodyViewerSurfaceBuilder> measureBodySurfaceProvider =
    Provider<BodyViewerSurfaceBuilder>((ref) => modelViewerSurface);

/// The person's 3D body at the width it has: 440 high where Figma draws it, a
/// phone-width stage (1.15 of the width, 320 to 440) on a phone. Its loading
/// view is [Body3D]'s own skeleton at the same height, so nothing moves when
/// the body arrives. It reads the body again after the vault changes.
class MeasureBody3D extends ConsumerWidget {
  const MeasureBody3D({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(
      vaultViewModelProvider,
      (_, _) => ref.invalidate(body3dProvider),
    );
    return LayoutBuilder(
      builder: (context, box) => Body3D(
        flat: true,
        height:
            MeasureStage.maybeOf(context) ?? measureBodyHeight(box.maxWidth),
        onMeasure: () => unawaited(showCaptureOptionsSheet(context, ref)),
        surfaceBuilder: ref.watch(measureBodySurfaceProvider),
      ),
    );
  }
}

/// The stage's height for a column [width]: 1.15 of it, from 320 to 440.
double measureBodyHeight(double width) => (width * 1.15).clamp(320.0, 440.0);

/// R6 and R13: the Measure tab, the home of the measurement vault. Once
/// someone has measured it shows their measurements in cm or inches, Copy
/// for Swaves, Share, Measure Again, the 3D body slot and the history of past
/// sessions. Before that it is the vault's empty state with the capture
/// options. Mounted at `MeasureRoute` and by the tab bar.
class MeasureTabScreen extends ConsumerWidget {
  const MeasureTabScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(vaultViewModelProvider);
    return Scaffold(
      backgroundColor: context.pageGround,
      body: SafeArea(
        child: switch (state) {
          AsyncData(:final value) when value.isEmpty => const _MeasureEmpty(),
          AsyncData(:final value) => _MeasureBody(sessions: value),
          AsyncError() => const VaultLoadError(tab: true),
          _ => VaultSkeleton(
            showBack: false,
            title: context.l10n.measureTabTitle,
          ),
        },
      ),
    );
  }
}

class _MeasureEmpty extends ConsumerWidget {
  const _MeasureEmpty();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: <Widget>[
        AppHeader(title: context.l10n.measureTabTitle),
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
}

class _MeasureBody extends ConsumerWidget {
  const _MeasureBody({required this.sessions});

  final List<MeasurementSession> sessions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final now = ref.watch(clockProvider)();
    final template = ref.watch(manualTemplateProvider).value;
    final metrics = metricsOf(sessions);
    final latest = <Measurement>[for (final m in metrics) m.latest];
    final newest = sessions.first;
    final days = now.difference(newest.createdAt).inDays;
    final stateLabel = days < 30
        ? l10n.vaultFreshnessFresh
        : days <= 90
        ? l10n.vaultFreshnessAging
        : l10n.vaultFreshnessStale;
    final body = ref.watch(measureBodySlotProvider)(context);
    final wide = isYouWide(context);

    return MeasurementsView(
      initialUnit: ref.watch(measurementUnitProvider),
      onUnitChanged: (unit) =>
          unawaited(ref.read(measurementUnitProvider.notifier).pick(unit)),
      title: l10n.measureTabTitle,
      eyebrow: days < 1 ? l10n.vaultEyebrowToday : l10n.vaultEyebrowDays(days),
      heading: l10n.vaultHeading,
      onBack: null,
      // Always a top, so the list is the same structure with or without the
      // body: an empty slot is zero high.
      top: body ?? const SizedBox.shrink(),
      stage: body,
      readout: measurementsStatus(
        context,
        measurements: latest,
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
            onTap: null,
          ),
      ],
      footer: _History(sessions: sessions),
      footerBuilder: (unit) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          if (!wide) _copyButton(context, latest, unit, template),
          _History(sessions: sessions),
        ],
      ),
      actionsBuilder: (unit) {
        final swaves = swavesPasteText(latest, unit: unit, template: template);
        final again = Button(
          label: l10n.measureTabMeasureAgain,
          expand: true,
          onPressed: () => unawaited(showCaptureOptionsSheet(context, ref)),
        );
        final share = Button(
          label: l10n.vaultShare,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => unawaited(
            shareMeasurements(
              context,
              ref,
              newest: newest,
              latestValues: latest,
              swavesText: swaves,
              unit: unit,
            ),
          ),
        );
        if (!wide) {
          // One compact row: the primary, then the outline.
          return Row(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Expanded(flex: 3, child: again),
              Expanded(flex: 2, child: share),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s8,
          children: youActions(context, <Widget>[
            again,
            if (swaves.isNotEmpty) _copyButton(context, latest, unit, template),
            share,
          ]),
        );
      },
    );
  }

  Widget _copyButton(
    BuildContext context,
    List<Measurement> latest,
    MeasureUnit unit,
    MeasurementTemplate? template,
  ) {
    final swaves = swavesPasteText(latest, unit: unit, template: template);
    return Button(
      label: context.l10n.vaultCopyForSwaves,
      kind: ButtonKind.secondary,
      expand: true,
      onPressed: swaves.isEmpty
          ? null
          : () => unawaited(copyForSwaves(context, swaves)),
    );
  }
}

/// The past sessions, newest first; a row opens the sessions sheet where each
/// can be exported or deleted.
class _History extends StatelessWidget {
  const _History({required this.sessions});

  final List<MeasurementSession> sessions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    String method(MeasurementSession s) =>
        s.isManual ? l10n.vaultSessionManual : l10n.vaultSessionScan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          l10n.measureTabHistoryTitle,
          style: type.label.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        for (final session in sessions)
          AppTapArea(
            onPressed: () => unawaited(showSessionsSheet(context)),
            radius: BorderRadius.circular(context.appRadii.md),
            semanticLabel: formatMonthDayYear(session.createdAt),
            builder: (context, state) => ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppLayoutTokens.touchTarget,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  Text(
                    formatMonthDayYear(session.createdAt),
                    style: type.body.copyWith(color: colors.textPrimary),
                  ),
                  Flexible(
                    child: Text(
                      '${method(session)} · '
                      '${l10n.vaultSessionCount(session.measurements.length)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
