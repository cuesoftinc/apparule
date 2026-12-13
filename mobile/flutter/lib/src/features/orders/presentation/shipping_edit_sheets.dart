import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/parse_amount.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:apparule/src/features/orders/domain/shipping.dart';
import 'package:flutter/widgets.dart';

/// The designer's parcel editor (R48): the piece as weighed and packed, each
/// field with its help. Resolves true once [onSave] accepted the parcel.
Future<bool?> showParcelSheet(
  BuildContext context, {
  required ShippingParcel parcel,
  required List<ShippingGarment> garments,
  required Future<void> Function(ShippingParcel parcel) onSave,
}) {
  return Sheet.show<bool>(
    context,
    title: context.l10n.parcelSheetTitle,
    child: _ParcelForm(parcel: parcel, garments: garments, onSave: onSave),
  );
}

class _ParcelForm extends StatefulWidget {
  const _ParcelForm({
    required this.parcel,
    required this.garments,
    required this.onSave,
  });

  final ShippingParcel parcel;
  final List<ShippingGarment> garments;
  final Future<void> Function(ShippingParcel parcel) onSave;

  @override
  State<_ParcelForm> createState() => _ParcelFormState();
}

class _ParcelFormState extends State<_ParcelForm> {
  late String _garment = widget.parcel.garmentType;
  late final Map<String, TextEditingController> _c =
      <String, TextEditingController>{
        'weight_g': TextEditingController(text: '${widget.parcel.weightG}'),
        'length_cm': TextEditingController(text: '${widget.parcel.lengthCm}'),
        'width_cm': TextEditingController(text: '${widget.parcel.widthCm}'),
        'height_cm': TextEditingController(text: '${widget.parcel.heightCm}'),
      };
  Map<String, String> _errors = const <String, String>{};
  bool _busy = false;

  @override
  void dispose() {
    for (final controller in _c.values) {
      controller.dispose();
    }
    super.dispose();
  }

  int _n(String key) => int.tryParse(_c[key]!.text.trim()) ?? 0;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _errors = const <String, String>{};
    });
    try {
      await widget.onSave(
        ShippingParcel(
          garmentType: _garment,
          weightG: _n('weight_g'),
          lengthCm: _n('length_cm'),
          widthCm: _n('width_cm'),
          heightCm: _n('height_cm'),
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on OrderException catch (error) {
      if (mounted) setState(() => _errors = error.fields);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final garment = widget.garments
        .where((g) => g.type == _garment)
        .firstOrNull;
    Widget field(String key, String label, String help, String hint) =>
        AppTextField(
          label: label,
          hintText: hint,
          helperText: help,
          controller: _c[key],
          errorText: _errors[key],
          invalid: _errors.containsKey(key),
          keyboardType: TextInputType.number,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppLayoutTokens.blockGap,
      children: <Widget>[
        Text(
          l10n.parcelIntro,
          style: context.appType.caption.copyWith(
            color: context.appColors.textSecondary,
          ),
        ),
        AppSelectField(
          label: l10n.parcelGarment,
          value: garment?.label ?? _garment,
          helperText: l10n.parcelGarmentHelp,
          errorText: _errors['garment_type'],
          onPressed: () async {
            final picked = await showAppSelectSheet<String>(
              context,
              title: l10n.parcelGarment,
              selected: _garment,
              options: <AppSelectOption<String>>[
                for (final g in widget.garments)
                  AppSelectOption<String>(value: g.type, label: g.label),
              ],
            );
            if (picked != null) setState(() => _garment = picked);
          },
        ),
        field(
          'weight_g',
          l10n.parcelWeight,
          l10n.parcelWeightHelp,
          l10n.fieldHintParcelWeight,
        ),
        field(
          'length_cm',
          l10n.parcelLength,
          l10n.parcelLengthHelp,
          l10n.fieldHintParcelSize,
        ),
        field(
          'width_cm',
          l10n.parcelWidth,
          l10n.parcelWidthHelp,
          l10n.fieldHintParcelSize,
        ),
        field(
          'height_cm',
          l10n.parcelHeight,
          l10n.parcelHeightHelp,
          l10n.fieldHintParcelSize,
        ),
        Button(
          label: l10n.parcelSave,
          expand: true,
          loading: _busy,
          onPressed: _busy ? null : () => unawaited(_save()),
        ),
      ],
    );
  }
}

/// The designer's customs editor (R48): contents, HS code (with a picker of
/// the codes the API maps), quantity, declared value and origin per line.
Future<bool?> showCustomsSheet(
  BuildContext context, {
  required List<CustomsItem> items,
  required String currency,
  required List<ShippingGarment> garments,
  required Future<void> Function(List<CustomsItem> items) onSave,
}) {
  return Sheet.show<bool>(
    context,
    title: context.l10n.customsSheetTitle,
    child: _CustomsForm(
      items: items,
      currency: currency,
      garments: garments,
      onSave: onSave,
    ),
  );
}

class _CustomsForm extends StatefulWidget {
  const _CustomsForm({
    required this.items,
    required this.currency,
    required this.garments,
    required this.onSave,
  });

  final List<CustomsItem> items;
  final String currency;
  final List<ShippingGarment> garments;
  final Future<void> Function(List<CustomsItem> items) onSave;

  @override
  State<_CustomsForm> createState() => _CustomsFormState();
}

class _CustomsFormState extends State<_CustomsForm> {
  late final List<Map<String, TextEditingController>> _rows =
      <Map<String, TextEditingController>>[
        for (final item in widget.items)
          <String, TextEditingController>{
            'description': TextEditingController(text: item.description),
            'hs_code': TextEditingController(text: item.hsCode),
            'quantity': TextEditingController(text: '${item.quantity}'),
            'declared': TextEditingController(
              text: minorToInput(item.declaredCents, currency: widget.currency),
            ),
            'origin': TextEditingController(text: item.originCountry),
          },
      ];
  Map<String, String> _errors = const <String, String>{};
  bool _busy = false;

  @override
  void dispose() {
    for (final row in _rows) {
      for (final controller in row.values) {
        controller.dispose();
      }
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _errors = const <String, String>{};
    });
    try {
      await widget.onSave(<CustomsItem>[
        for (final row in _rows)
          CustomsItem(
            description: row['description']!.text,
            hsCode: row['hs_code']!.text,
            originCountry: row['origin']!.text.trim().toUpperCase(),
            quantity: int.tryParse(row['quantity']!.text.trim()) ?? 0,
            declaredCents:
                parseAmountMinor(
                  row['declared']!.text,
                  currency: widget.currency,
                ) ??
                0,
          ),
      ]);
      if (mounted) Navigator.of(context).pop(true);
    } on OrderException catch (error) {
      if (mounted) setState(() => _errors = error.fields);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final options = hsCodeOptions(widget.garments);
    Widget field(
      int i,
      String key,
      String errorKey,
      String label,
      String help,
      String hint, {
      TextInputType? type,
    }) => AppTextField(
      label: label,
      hintText: hint,
      helperText: help,
      controller: _rows[i][key],
      errorText: _errors['customs[$i].$errorKey'],
      invalid: _errors.containsKey('customs[$i].$errorKey'),
      keyboardType: type,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppLayoutTokens.blockGap,
      children: <Widget>[
        Text(
          l10n.customsIntro,
          style: context.appType.caption.copyWith(
            color: context.appColors.textSecondary,
          ),
        ),
        for (final i in List<int>.generate(_rows.length, (i) => i)) ...<Widget>[
          field(
            i,
            'description',
            'description',
            l10n.customsContents,
            l10n.customsContentsHelp,
            l10n.fieldHintCustomsContents,
          ),
          AppSelectField(
            key: ValueKey<String>('hs-picker-$i'),
            label: l10n.customsHsPicker,
            hintText: l10n.customsHsPickerHint,
            value: options
                .where((o) => o.code == _rows[i]['hs_code']!.text.trim())
                .map((o) => '${o.code} · ${o.label}')
                .firstOrNull,
            onPressed: () async {
              final picked = await showAppSelectSheet<String>(
                context,
                title: l10n.customsHsPicker,
                selected: _rows[i]['hs_code']!.text.trim(),
                options: <AppSelectOption<String>>[
                  for (final o in options)
                    AppSelectOption<String>(
                      value: o.code,
                      label: o.code,
                      detail: o.label,
                    ),
                ],
              );
              if (picked != null) {
                setState(() => _rows[i]['hs_code']!.text = picked);
              }
            },
          ),
          field(
            i,
            'hs_code',
            'hs_code',
            l10n.customsHsCode,
            l10n.customsHsHelp,
            l10n.fieldHintHsCode,
            type: TextInputType.number,
          ),
          field(
            i,
            'quantity',
            'quantity',
            l10n.customsQuantity,
            l10n.customsQuantityHelp,
            l10n.fieldHintCount,
            type: TextInputType.number,
          ),
          field(
            i,
            'declared',
            'declared_cents',
            l10n.customsDeclared(currencySymbol(widget.currency)),
            l10n.customsDeclaredHelp,
            l10n.fieldHintAmount,
            type: const TextInputType.numberWithOptions(decimal: true),
          ),
          field(
            i,
            'origin',
            'origin_country',
            l10n.customsMadeIn,
            l10n.customsMadeInHelp,
            l10n.fieldHintMadeIn,
          ),
        ],
        if (_errors['customs'] case final message?)
          Text(
            message,
            style: context.appType.caption.copyWith(
              color: context.appColors.error,
            ),
          ),
        Button(
          label: l10n.customsSave,
          expand: true,
          loading: _busy,
          onPressed: _busy ? null : () => unawaited(_save()),
        ),
      ],
    );
  }
}
