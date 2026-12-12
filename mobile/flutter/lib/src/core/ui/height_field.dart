import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// HeightUnitSwitch — the Figma `Unit Switch` set (1055:45477): the Segmented
/// Control with "ft in" and "cm".
class HeightUnitSwitch extends StatelessWidget {
  const HeightUnitSwitch({
    required this.unit,
    required this.onChanged,
    super.key,
  });

  final HeightUnit unit;
  final ValueChanged<HeightUnit>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Semantics(
      container: true,
      label: l10n.heightUnitSwitchA11y,
      child: AppSegmentedControl<HeightUnit>(
        segments: <(HeightUnit, String)>[
          (HeightUnit.ftIn, l10n.heightUnitFtIn),
          (HeightUnit.cm, l10n.heightUnitCm),
        ],
        selected: unit,
        onChanged: onChanged,
      ),
    );
  }
}

/// HeightField — the Figma `Height Field` set (1055:45630): a label, then
/// either two boxes (feet and inches) or one (centimetres) with their unit
/// suffixes, and a helper line. [valueCm] is canonical; [onChanged] reports
/// the cm the boxes hold (null while a box is empty or out of its own range).
/// States are runtime: hover and focus per box (AppTextField), Filled, Error
/// ([invalid] or inches over 11.99) and Disabled.
class HeightField extends StatefulWidget {
  const HeightField({
    required this.unit,
    required this.valueCm,
    required this.onChanged,
    this.label,
    this.helperText,
    this.invalid = false,
    this.enabled = true,
    super.key,
  });

  final HeightUnit unit;
  final double? valueCm;
  final ValueChanged<double?> onChanged;
  final String? label;

  /// The helper line; defaults to the 100–230 cm gate in [unit] words.
  final String? helperText;

  /// Out of range: both boxes and the helper line take the danger colour.
  final bool invalid;
  final bool enabled;

  @override
  State<HeightField> createState() => _HeightFieldState();
}

class _HeightFieldState extends State<HeightField> {
  final TextEditingController _feet = TextEditingController();
  final TextEditingController _inches = TextEditingController();
  final TextEditingController _cm = TextEditingController();

  /// The last cm this field reported; a different incoming value is an
  /// outside change and rewrites the boxes.
  double? _reported;

  @override
  void initState() {
    super.initState();
    _reported = widget.valueCm;
    _write(widget.valueCm);
  }

  @override
  void didUpdateWidget(HeightField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.unit != widget.unit || widget.valueCm != _reported) {
      _reported = widget.valueCm;
      _write(widget.valueCm);
    }
  }

  @override
  void dispose() {
    _feet.dispose();
    _inches.dispose();
    _cm.dispose();
    super.dispose();
  }

  void _write(double? cm) {
    if (cm == null) {
      _feet.text = '';
      _inches.text = '';
      _cm.text = '';
      return;
    }
    final (:feet, :inches) = feetInchesOf(cm);
    _feet.text = '$feet';
    _inches.text = trimNumber(inches);
    _cm.text = trimNumber(roundCm(cm));
  }

  void _report(double? cm) {
    _reported = cm;
    widget.onChanged(cm);
  }

  void _typedFtIn(String _) {
    _report(parseFeetInches(_feet.text, _inches.text));
    setState(() {});
  }

  void _typedCm(String raw) => _report(parseCentimetres(raw));

  bool get _inchesOver {
    final inches = double.tryParse(_inches.text.trim());
    return inches != null && inches > 11.99;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final ftIn = widget.unit == HeightUnit.ftIn;
    final inchesBad = ftIn && _inchesOver;
    final invalid = widget.invalid || inchesBad;
    final helper =
        widget.helperText ?? l10n.heightHelper(heightRangeText(widget.unit));

    return Opacity(
      opacity: widget.enabled ? 1 : 0.4,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (widget.label != null) ...<Widget>[
            Text(
              widget.label!,
              style: typography.label.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: AppSpaceTokens.s6),
          ],
          if (ftIn)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s16,
              children: <Widget>[
                Expanded(
                  child: _box(
                    label: l10n.heightFeetA11y,
                    controller: _feet,
                    suffix: l10n.heightFeetSuffix,
                    hint: l10n.fieldHintHeightFeet,
                    invalid: widget.invalid,
                    keyboardType: TextInputType.number,
                    pattern: RegExp(r'^\d{0,1}$'),
                    action: TextInputAction.next,
                    onChanged: _typedFtIn,
                  ),
                ),
                Expanded(
                  child: _box(
                    label: l10n.heightInchesA11y,
                    controller: _inches,
                    suffix: l10n.heightInchesSuffix,
                    hint: l10n.fieldHintHeightInches,
                    invalid: widget.invalid || inchesBad,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    pattern: RegExp(r'^\d{0,2}(\.\d{0,2})?$'),
                    action: TextInputAction.done,
                    onChanged: _typedFtIn,
                  ),
                ),
              ],
            )
          else
            _box(
              label: l10n.heightCmA11y,
              controller: _cm,
              suffix: l10n.heightUnitCm,
              hint: l10n.fieldHintHeightCm,
              invalid: widget.invalid,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              pattern: RegExp(r'^\d{0,3}(\.\d{0,1})?$'),
              action: TextInputAction.done,
              onChanged: _typedCm,
            ),
          const SizedBox(height: AppSpaceTokens.s6),
          Text(
            helper,
            style: typography.caption.copyWith(
              color: invalid ? colors.stateDanger : colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _box({
    required String label,
    required TextEditingController controller,
    required String suffix,
    required String hint,
    required bool invalid,
    required TextInputType keyboardType,
    required RegExp pattern,
    required TextInputAction action,
    required ValueChanged<String> onChanged,
  }) {
    return Semantics(
      label: label,
      textField: true,
      child: AppTextField(
        controller: controller,
        unit: suffix,
        hintText: hint,
        invalid: invalid,
        enabled: widget.enabled,
        keyboardType: keyboardType,
        textInputAction: action,
        inputFormatters: <TextInputFormatter>[_PatternFormatter(pattern)],
        onChanged: onChanged,
      ),
    );
  }
}

/// Keeps only edits whose whole text still matches [pattern].
class _PatternFormatter extends TextInputFormatter {
  const _PatternFormatter(this.pattern);

  final RegExp pattern;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => pattern.hasMatch(newValue.text) ? newValue : oldValue;
}

/// HeightReadout — the Figma `Height Input` of the capture controls: the label
/// over the height in feet and inches (two cells) or centimetres (one), ruled
/// like the Height Field. A tap opens the height sheet.
class HeightReadout extends StatelessWidget {
  const HeightReadout({
    required this.unit,
    required this.heightCm,
    required this.radius,
    required this.onPressed,
    this.label,
    super.key,
  });

  final HeightUnit unit;
  final double? heightCm;
  final double radius;
  final VoidCallback onPressed;

  /// The label; defaults to "Your Height".
  final String? label;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final cm = heightCm;
    final label = this.label ?? l10n.captureHeightLabel;
    final cells = <(String, String)>[
      if (cm != null && unit == HeightUnit.ftIn) ...<(String, String)>[
        ('${feetInchesOf(cm).feet}', l10n.heightFeetSuffix),
        (trimNumber(feetInchesOf(cm).inches), l10n.heightInchesSuffix),
      ] else if (cm != null)
        (trimNumber(roundCm(cm)), l10n.heightUnitCm),
    ];

    Widget cell((String, String) cell) => Expanded(
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.lineHairline)),
        ),
        child: LayoutBuilder(
          builder: (context, box) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: box.maxWidth),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  Text(
                    cell.$1,
                    maxLines: 1,
                    style: typography.body.copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    cell.$2,
                    maxLines: 1,
                    style: typography.body.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: typography.label.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AppSpaceTokens.s6),
        AppPressable(
          onPressed: onPressed,
          semanticLabel: cm == null
              ? '$label, ${l10n.captureHeightAdd}'
              : '$label, ${formatHeight(cm, unit)}',
          excludeSemantics: true,
          builder: (context, state) => Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              if (cm == null)
                Container(
                  height: 52,
                  alignment: AlignmentDirectional.centerStart,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: colors.lineHairline),
                    ),
                  ),
                  child: Text(
                    l10n.captureHeightAdd,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.body.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                )
              else
                Row(
                  spacing: AppSpaceTokens.s16,
                  children: cells.map(cell).toList(),
                ),
              ...appControlOverlays(
                context,
                state,
                radius: BorderRadius.circular(radius),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
