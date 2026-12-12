import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:apparule/src/core/utils/weight_unit.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// WeightField (R38): the optional weight beside the height, one box in
/// kilograms or pounds with the height's own unit. [valueKg] is canonical;
/// [onChanged] reports the kg the box holds, or null while it is empty or out
/// of the 25 to 300 kg gate. An empty box is valid: weight is optional.
class WeightField extends StatefulWidget {
  const WeightField({
    required this.unit,
    required this.valueKg,
    required this.onChanged,
    this.label,
    super.key,
  });

  final HeightUnit unit;
  final double? valueKg;
  final ValueChanged<double?> onChanged;
  final String? label;

  @override
  State<WeightField> createState() => _WeightFieldState();
}

class _WeightFieldState extends State<WeightField> {
  final TextEditingController _box = TextEditingController();
  double? _reported;
  bool _outOfRange = false;

  bool get _pounds => weightInPounds(widget.unit);

  @override
  void initState() {
    super.initState();
    _reported = widget.valueKg;
    _write(widget.valueKg);
  }

  @override
  void didUpdateWidget(WeightField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.unit != widget.unit || widget.valueKg != _reported) {
      _reported = widget.valueKg;
      _outOfRange = false;
      _write(widget.valueKg);
    }
  }

  @override
  void dispose() {
    _box.dispose();
    super.dispose();
  }

  void _write(double? kg) {
    _box.text = kg == null ? '' : weightBoxText(kg, pounds: _pounds);
  }

  void _typed(String raw) {
    final kg = parseWeightKg(raw, pounds: _pounds);
    final inRange = weightInRange(kg);
    setState(() => _outOfRange = raw.trim().isNotEmpty && !inRange);
    _reported = inRange ? kg : null;
    widget.onChanged(_reported);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final helper = _outOfRange
        ? l10n.weightHelperRange(weightRangeText(pounds: _pounds))
        : l10n.weightHelper;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (widget.label != null) ...<Widget>[
          Text(
            widget.label!,
            style: type.label.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AppSpaceTokens.s6),
        ],
        Semantics(
          label: l10n.weightFieldA11y,
          textField: true,
          child: AppTextField(
            controller: _box,
            unit: _pounds ? l10n.weightUnitLb : l10n.weightUnitKg,
            hintText: _pounds ? l10n.fieldHintWeightLb : l10n.fieldHintWeightKg,
            invalid: _outOfRange,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.allow(
                RegExp(r'^\d{0,3}(\.\d{0,1})?$'),
              ),
            ],
            onChanged: _typed,
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s6),
        Text(
          helper,
          style: type.caption.copyWith(
            color: _outOfRange ? colors.stateDanger : colors.textSecondary,
          ),
        ),
      ],
    );
  }
}
