import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/utils/region_currency.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The currency the viewer reads converted prices in: the account's own
/// country first, then the phone's region; null when neither names a known
/// currency, and then no conversion is shown.
final Provider<String?> viewerCurrencyProvider = Provider<String?>((ref) {
  final country = ref.watch(settingsViewModelProvider).value?.location?.country;
  return currencyForRegion(country) ??
      currencyForRegion(ref.watch(deviceRegionProvider));
});
