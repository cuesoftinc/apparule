import 'dart:async';

import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/orders/presentation/pad/pad_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The ISO 3166-1 alpha-2 code [text] names: a code as it is (upper case), a
/// country's name from [countries] as its code; any other text unchanged.
String isoCountryCode(String text, Iterable<CountryInfo>? countries) {
  final value = text.trim();
  if (RegExp(r'^[A-Za-z]{2}$').hasMatch(value)) return value.toUpperCase();
  final lower = value.toLowerCase();
  for (final country in countries ?? const <CountryInfo>[]) {
    if (country.name.toLowerCase() == lower) return country.code;
  }
  return text;
}

/// Listed by the API but with nobody to deliver to: Antarctica and the
/// uninhabited or outlying territories.
const Set<String> _notDeliverable = <String>{
  'AQ',
  'BV',
  'GS',
  'HM',
  'TF',
  'UM',
};

/// A delivery address's country, picked from the API's countries and held in
/// [controller] as its ISO code. A name saved earlier as text becomes its code
/// once the countries are read.
class CountryField extends ConsumerStatefulWidget {
  const CountryField({
    required this.controller,
    required this.label,
    this.errorText,
    this.onChanged,
    this.pad = false,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? errorText;
  final VoidCallback? onChanged;

  /// The tablet layout's underlined field.
  final bool pad;

  @override
  ConsumerState<CountryField> createState() => _CountryFieldState();
}

class _CountryFieldState extends ConsumerState<CountryField> {
  bool _picking = false;

  Future<void> _pick() async {
    if (_picking) return;
    _picking = true;
    try {
      final countries = await readReference(ref, countriesProvider);
      if (!mounted) return;
      if (countries == null || countries.isEmpty) {
        // A failed read is asked again now, not on the backoff.
        ref.invalidate(countriesProvider);
        showAppToast(
          context,
          context.l10n.screenLoadFailed,
          kind: ToastKind.error,
        );
        return;
      }
      final picked = await showAppSelectSheet<String>(
        context,
        title: context.l10n.requestCountry,
        searchAbove: 0,
        selected: isoCountryCode(widget.controller.text, countries),
        options: <AppSelectOption<String>>[
          for (final country in countries)
            if (!_notDeliverable.contains(country.code) ||
                country.code ==
                    isoCountryCode(widget.controller.text, countries))
              AppSelectOption<String>(
                value: country.code,
                label: country.name,
              ),
        ],
      );
      if (picked != null && mounted) {
        widget.controller.text = picked;
        widget.onChanged?.call();
      }
    } finally {
      _picking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final countries = ref.watch(countriesProvider).value;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final text = widget.controller.text.trim();
        final code = isoCountryCode(text, countries);
        if (countries != null && code != text) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && widget.controller.text.trim() == text) {
              widget.controller.text = code;
            }
          });
        }
        final value = text.isEmpty
            ? null
            : countryByCode(countries, code)?.name ?? text;
        return widget.pad
            ? PadSelectField(
                label: widget.label,
                value: value,
                hintText: context.l10n.editProfileCountryHint,
                errorText: widget.errorText,
                onPressed: () => unawaited(_pick()),
              )
            : AppSelectField(
                label: widget.label,
                value: value,
                hintText: context.l10n.editProfileCountryHint,
                errorText: widget.errorText,
                onPressed: () => unawaited(_pick()),
              );
      },
    );
  }
}
