import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/accuracy_disclaimer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/measurement_row.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/measure_marks.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart'
    show MetricEntry;
import 'package:material_ui/material_ui.dart';

/// The two lists the filter chips choose between.
enum MeasureFilter { all, needsCheck }

/// Whether a metric's latest value needs a check on the tape.
bool metricNeedsCheck(MetricEntry metric) => needsVerify(metric.latest);

/// The pinned head of the Measure sheet and pane (Figma `Sheet`, 122 high):
/// the title and freshness line with Measure Again, then either the three
/// key figures ([keys], at the peek stop) or the filter chips and the unit
/// switch.
class MeasureHeader extends StatelessWidget {
  const MeasureHeader({
    required this.title,
    required this.subtitle,
    required this.onMeasureAgain,
    required this.keys,
    required this.peek,
    required this.filter,
    required this.onFilter,
    required this.allCount,
    required this.checkCount,
    required this.unit,
    required this.onUnit,
    this.side = AppSpaceTokens.s20,
    this.top = 24,
    super.key,
  });

  final String title;
  final String subtitle;
  final VoidCallback onMeasureAgain;

  /// The key figures drawn in place of the filters while [peek].
  final List<({String label, String value})> keys;
  final bool peek;
  final MeasureFilter filter;
  final ValueChanged<MeasureFilter> onFilter;
  final int allCount;
  final int checkCount;
  final MeasureUnit unit;
  final ValueChanged<MeasureUnit> onUnit;

  /// The inset at both sides: 20 on the sheet, 24 on the iPad pane.
  final double side;

  /// The room above the title: the grabber's, 24 on the sheet.
  final double top;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Padding(
      // The button's 44 slot starts 2 above its 40 face.
      padding: EdgeInsetsDirectional.fromSTEB(side, top - 2, side, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpaceTokens.s2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.barTitle.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpaceTokens.s2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.label.copyWith(color: colors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s12),
              Button(
                label: l10n.measureTabMeasureAgain,
                kind: ButtonKind.raised,
                size: ButtonSize.sm,
                onPressed: onMeasureAgain,
              ),
            ],
          ),
          if (peek)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Row(
                children: <Widget>[
                  for (final key in keys)
                    Expanded(
                      child: Column(
                        key: Key('measure-key-${key.label}'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            key.label,
                            maxLines: 1,
                            style: type.label.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                          Text(
                            key.value,
                            maxLines: 1,
                            style: type.measureFigure.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
              child: Row(
                children: <Widget>[
                  AppChip(
                    label: l10n.measureFilterAll(allCount),
                    selected: filter == MeasureFilter.all,
                    onPressed: () => onFilter(MeasureFilter.all),
                  ),
                  const SizedBox(width: AppSpaceTokens.s8),
                  AppChip(
                    label: l10n.measureFilterNeedsCheck(checkCount),
                    selected: filter == MeasureFilter.needsCheck,
                    onPressed: checkCount == 0
                        ? null
                        : () => onFilter(MeasureFilter.needsCheck),
                  ),
                  const Spacer(),
                  AppSegmentedControl<MeasureUnit>(
                    segments: <(MeasureUnit, String)>[
                      (MeasureUnit.inch, l10n.resultsUnitIn),
                      (MeasureUnit.cm, l10n.resultsUnitCm),
                    ],
                    selected: unit,
                    onChanged: onUnit,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The rows of the Measure sheet and pane as slivers: [items] grouped head to
/// toe under their section labels, one column; or, with [columns] 2, in two
/// columns with no labels. The [selected] measurement is opened in place
/// (one column) or drawn on the wash with its detail above the columns (two).
List<Widget> measureRowSlivers(
  BuildContext context, {
  required List<MetricEntry> items,
  required MeasureUnit unit,
  required String? selected,
  required ValueChanged<String> onSelect,
  required ValueChanged<MetricEntry> onEdit,
  required VoidCallback onGuide,
  required Key detailKey,
  int columns = 1,
  double side = AppSpaceTokens.s20,
}) {
  final l10n = context.l10n;
  final colors = context.appColors;
  final type = context.appType;
  final inset = EdgeInsets.symmetric(horizontal: side);

  Widget row(MetricEntry metric, {required bool inPlace}) {
    final label = humanizeMeasureName(metric.name, l10n);
    final value = formatCm(metric.latest.valueCm, unit);
    final verify = metricNeedsCheck(metric);
    if (inPlace && metric.name == selected) {
      return Padding(
        key: detailKey,
        padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s4),
        child: _detail(context, metric, unit, onSelect, onEdit, onGuide),
      );
    }
    return AppMeasurementRow(
      label: label,
      value: value,
      verify: verify,
      verifyLabel: verify ? l10n.resultsVerify : null,
      compact: true,
      selected: metric.name == selected,
      onPressed: () => onSelect(metric.name),
    );
  }

  final disclaimer = SliverToBoxAdapter(
    child: Padding(
      padding: EdgeInsets.fromLTRB(side, AppSpaceTokens.s16, side, 0),
      child: const AccuracyDisclaimer(),
    ),
  );

  if (columns == 2) {
    final half = (items.length + 1) ~/ 2;
    final picked = items.where((m) => m.name == selected).firstOrNull;
    Widget column(List<MetricEntry> list) => Column(
      children: <Widget>[for (final m in list) row(m, inPlace: false)],
    );
    return <Widget>[
      if (picked != null)
        SliverToBoxAdapter(
          child: Padding(
            key: detailKey,
            padding: EdgeInsets.fromLTRB(side, 0, side, AppSpaceTokens.s8),
            child: _detail(context, picked, unit, onSelect, onEdit, onGuide),
          ),
        ),
      SliverToBoxAdapter(
        child: Padding(
          padding: inset,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: column(items.take(half).toList())),
              const SizedBox(width: AppSpaceTokens.s24),
              Expanded(child: column(items.skip(half).toList())),
            ],
          ),
        ),
      ),
      disclaimer,
    ];
  }

  final groups = groupHeadToToe<MetricEntry>(items, (m) => m.name);
  return <Widget>[
    for (final (index, (group, list)) in groups.indexed) ...<Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(side, index == 0 ? 9 : 16, side, 6),
          child: Semantics(
            header: true,
            child: Text(
              group.label(l10n),
              style: type.label.copyWith(color: colors.textSecondary),
            ),
          ),
        ),
      ),
      SliverPadding(
        padding: inset,
        sliver: SliverList.list(
          children: <Widget>[for (final m in list) row(m, inPlace: true)],
        ),
      ),
    ],
    disclaimer,
  ];
}

Widget _detail(
  BuildContext context,
  MetricEntry metric,
  MeasureUnit unit,
  ValueChanged<String> onSelect,
  ValueChanged<MetricEntry> onEdit,
  VoidCallback onGuide,
) {
  final l10n = context.l10n;
  final verify = metricNeedsCheck(metric);
  return AppMeasurementDetail(
    label: humanizeMeasureName(metric.name, l10n),
    value: formatCm(metric.latest.valueCm, unit),
    verify: verify,
    verifyLabel: verify ? l10n.resultsVerify : null,
    note: verify ? l10n.measureNeedsCheckNote : null,
    onClose: () => onSelect(metric.name),
    actions: Row(
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        Button(
          label: l10n.measureRowEdit,
          kind: ButtonKind.raised,
          size: ButtonSize.sm,
          onPressed: () => onEdit(metric),
        ),
        Button(
          label: l10n.guideTitle,
          kind: ButtonKind.ghost,
          size: ButtonSize.sm,
          onPressed: onGuide,
        ),
      ],
    ),
  );
}
