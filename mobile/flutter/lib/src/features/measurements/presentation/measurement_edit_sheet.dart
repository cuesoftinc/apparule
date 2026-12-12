import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/manual_measure_row.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/features/profile/data/measurement_unit_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The advisory range of [name] on either tailor template (A-10b), or a
/// band around [valueCm] for a name no template lists.
({double min, double max}) measureRange(String name, double valueCm) {
  for (final specs in kManualTemplates.values) {
    for (final spec in specs) {
      if (spec.name == name) return (min: spec.min, max: spec.max);
    }
  }
  return (min: valueCm * 0.5, max: valueCm * 1.5);
}

/// Opens the sheet that corrects one measurement with the tape-ruler row;
/// [onSave] receives the canonical cm value.
Future<void> showMeasurementEditSheet(
  BuildContext context, {
  required String name,
  required double valueCm,
  required Future<void> Function(double valueCm) onSave,
  List<double> history = const <double>[],
}) {
  return Sheet.show<void>(
    context,
    title: context.l10n.resultsEdit(humanizeMeasureName(name, context.l10n)),
    bodyPadding: EdgeInsets.zero,
    child: _EditBody(
      name: name,
      valueCm: valueCm,
      onSave: onSave,
      history: history,
    ),
  );
}

class _EditBody extends StatefulWidget {
  const _EditBody({
    required this.name,
    required this.valueCm,
    required this.onSave,
    required this.history,
  });

  final String name;
  final double valueCm;
  final Future<void> Function(double valueCm) onSave;
  final List<double> history;

  @override
  State<_EditBody> createState() => _EditBodyState();
}

class _EditBodyState extends State<_EditBody> {
  late double? _valueCm = widget.valueCm;
  late MeasureUnit _unit = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(measurementUnitProvider);
  bool _saving = false;

  Future<void> _save() async {
    final value = _valueCm;
    if (value == null) return;
    setState(() => _saving = true);
    final ok = await runAction(context, () => widget.onSave(value));
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final range = measureRange(widget.name, widget.valueCm);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s4,
        AppSpaceTokens.s20,
        AppSpaceTokens.s20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ManualMeasureRow(
            name: widget.name,
            valueCm: _valueCm,
            min: range.min,
            max: range.max,
            history: widget.history,
            unit: _unit,
            onChanged: (value) => setState(() => _valueCm = value),
            onUnitChanged: (unit) {
              setState(() => _unit = unit);
              unawaited(
                ProviderScope.containerOf(
                  context,
                  listen: false,
                ).read(measurementUnitProvider.notifier).pick(unit),
              );
            },
          ),
          const SizedBox(height: AppSpaceTokens.s16),
          Button(
            label: context.l10n.measureEditSave,
            expand: true,
            loading: _saving,
            onPressed: _valueCm == null ? null : _save,
          ),
        ],
      ),
    );
  }
}
