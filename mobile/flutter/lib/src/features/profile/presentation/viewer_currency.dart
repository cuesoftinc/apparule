import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The account's own country (its profile location, ISO 3166-1 alpha-2), or
/// null when the account has none or it is still loading; never assumed.
final Provider<String?> accountCountryProvider = Provider<String?>((ref) {
  final country = ref
      .watch(settingsViewModelProvider)
      .value
      ?.location
      ?.country
      .trim()
      .toUpperCase();
  return country == null || country.isEmpty ? null : country;
});
