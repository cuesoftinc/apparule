import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/floating_action_bar.dart';
import 'package:apparule/src/core/ui/height_field.dart';
import 'package:apparule/src/core/ui/manual_measure_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/weight_field.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/measure_when_needed.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// MI-13 manual entry — the C6 fallback (pages.md C6; flows/vault.md §2):
/// tape-measured values over the ManualMeasureRow kit, advisory
/// double-check hints (never a hard block), the sparkline preview
/// animating each entered value against the metric's vault history, and
/// a `method: manual` session save the vault lists like any scan.
class ManualEntryScreen extends ConsumerWidget {
  const ManualEntryScreen({super.key});

  /// Oldest → newest vault values per metric — the sparkline preview's
  /// base line (the entered value becomes its animated last point).
  static Map<String, List<double>> _histories(
    List<MeasurementSession> sessions,
  ) {
    final byName = <String, List<double>>{};
    for (final session in sessions.reversed) {
      for (final measurement in session.measurements) {
        (byName[measurement.name] ??= <double>[]).add(measurement.valueCm);
      }
    }
    return byName;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final state = ref.watch(manualEntryViewModelProvider);
    final viewModel = ref.read(manualEntryViewModelProvider.notifier);
    // A-10: the profile's template selects the field set; null (or a
    // still-loading read) shows the one-time chooser / a quiet hold.
    final template = ref.watch(manualTemplateProvider).value;
    final specs = template == null ? null : kManualTemplates[template]!;
    final histories = _histories(
      ref.watch(vaultViewModelProvider).value ?? const <MeasurementSession>[],
    );

    // R130: the height (required) and the optional weight lead the rows and
    // follow the rows' unit switch: feet and inches (pounds) or centimetres
    // (kilograms).
    final bodyUnit = state.unit == MeasureUnit.cm
        ? HeightUnit.cm
        : HeightUnit.ftIn;
    final bodyFields = <Widget>[
      HeightField(
        label: l10n.heightFieldLabel,
        unit: bodyUnit,
        valueCm: state.heightCm,
        onChanged: viewModel.setHeight,
      ),
      WeightField(
        label: l10n.weightFieldLabel,
        unit: bodyUnit,
        valueKg: state.weightKg,
        onChanged: viewModel.setWeight,
      ),
    ];

    ref.listen(manualEntryViewModelProvider, (previous, next) {
      if (next.saved && previous?.saved != true) {
        goAfterSave(context, ref);
      }
    });

    ManualMeasureRow row(ManualMeasureSpec spec) => ManualMeasureRow(
      name: spec.name,
      valueCm: state.valuesCm[spec.name],
      min: spec.min,
      max: spec.max,
      unit: state.unit,
      history: histories[spec.name] ?? const <double>[],
      onChanged: (value) => viewModel.setValue(spec.name, value),
      onUnitChanged: viewModel.setUnit,
      error: _advisory(l10n, state.valuesCm[spec.name], spec, state.unit),
    );

    Widget intro() => Text(
      l10n.manualEntryBody,
      style: typography.caption.copyWith(color: colors.textSecondary),
    );

    return AppScreen(
      title: l10n.manualEntryTitle,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          const HomeRoute().go(context);
        }
      },
      backLabel: l10n.captureBack,
      // The save floats over the foot of the list, with the way back to the
      // camera path under it (the canvas 267:2 escape hatch, the mirror of
      // the viewfinder's "Enter Manually Instead").
      bottomBar: specs == null
          ? null
          : FloatingActionBar.group(
              primary: Button(
                label: l10n.manualEntrySave,
                expand: true,
                loading: state.saving,
                onPressed: state.canSave ? viewModel.save : null,
              ),
              secondaries: <Button>[
                Button(
                  label: l10n.manualEntryUseCamera,
                  kind: ButtonKind.secondary,
                  expand: true,
                  onPressed: () =>
                      const CaptureRoute().pushReplacement(context),
                ),
              ],
            ),
      body: Builder(
        builder: (context) => specs == null
            // A-10 one-time chooser (flows/vault.md §2): the pick persists to
            // the profile, then the rows swap in place. Also covers the brief
            // profile read.
            ? ListView(
                padding: appScrollPadding(
                  context,
                  const EdgeInsets.all(AppLayoutTokens.pageMargin),
                ),
                children: <Widget>[
                  Text(
                    l10n.manualTemplateBody,
                    style: typography.caption.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppLayoutTokens.blockGap),
                  Row(
                    spacing: AppLayoutTokens.itemGap,
                    children: <Widget>[
                      Expanded(
                        child: Button(
                          label: l10n.manualTemplateWomen,
                          kind: ButtonKind.secondary,
                          expand: true,
                          loading: state.saving,
                          onPressed: () =>
                              viewModel.pickTemplate(MeasurementTemplate.women),
                        ),
                      ),
                      Expanded(
                        child: Button(
                          label: l10n.manualTemplateMen,
                          kind: ButtonKind.secondary,
                          expand: true,
                          loading: state.saving,
                          onPressed: () =>
                              viewModel.pickTemplate(MeasurementTemplate.men),
                        ),
                      ),
                    ],
                  ),
                ],
              )
            : !context.windowClass.isCompact
            ? _WideRows(
                intro: intro(),
                rows: <Widget>[...bodyFields, ...specs.map(row)],
              )
            : ListView(
                padding: appScrollPadding(
                  context,
                  const EdgeInsets.all(AppLayoutTokens.pageMargin),
                ),
                children: <Widget>[
                  intro(),
                  const SizedBox(height: AppLayoutTokens.blockGap),
                  for (final field in bodyFields) ...<Widget>[
                    field,
                    const SizedBox(height: AppLayoutTokens.itemGap),
                  ],
                  for (final (index, spec) in specs.indexed) ...<Widget>[
                    if (index > 0)
                      const SizedBox(height: AppLayoutTokens.itemGap),
                    row(spec),
                  ],
                ],
              ),
      ),
    );
  }

  /// The flows/vault.md §2 advisory: out-of-range asks for a double-check
  /// — bodies vary, so it never blocks the save. The range checks
  /// canonical cm; the copy renders it in the active display unit
  /// (inches by default, A-9).
  String? _advisory(
    AppLocalizations l10n,
    double? valueCm,
    ManualMeasureSpec spec,
    MeasureUnit unit,
  ) {
    if (valueCm == null || (valueCm >= spec.min && valueCm <= spec.max)) {
      return null;
    }
    return l10n.manualEntryDoubleCheck(
      displayBoundText(spec.min, unit),
      displayBoundText(spec.max, unit),
      unit == MeasureUnit.cm ? 'cm' : 'in',
    );
  }
}

/// Manual entry on a medium or expanded window (C84): the measurement rows
/// in as many columns as fit at [minRowWidth] each and the intro at a
/// readable measure above them; the actions float at the foot.
class _WideRows extends StatelessWidget {
  const _WideRows({required this.intro, required this.rows});

  /// The narrowest a row may be beside another.
  static const double minRowWidth = 360;

  final Widget intro;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final margin = AdaptiveMetrics.pageMargin(constraints.maxWidth);
        final content = constraints.maxWidth - 2 * margin;
        const gap = AppLayoutTokens.itemGap;
        final columns = ((content + gap) / (minRowWidth + gap)).floor().clamp(
          1,
          3,
        );
        final width = (content - gap * (columns - 1)) / columns;
        return ListView(
          padding: appScrollPadding(
            context,
            EdgeInsets.fromLTRB(margin, AppLayoutTokens.pageMargin, margin, 0),
          ),
          children: <Widget>[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AdaptiveMetrics.readableWidth,
                ),
                child: intro,
              ),
            ),
            const SizedBox(height: AppLayoutTokens.blockGap),
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: <Widget>[
                for (final row in rows) SizedBox(width: width, child: row),
              ],
            ),
          ],
        );
      },
    );
  }
}
