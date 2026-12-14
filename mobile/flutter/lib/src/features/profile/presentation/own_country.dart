import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/features/profile/presentation/viewer_currency.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The country a form starts on: the account's own (its saved location), else
/// the device's region; null when neither is known. Never a fixed country.
String? ownCountryCode({String? account, String? device}) {
  final own = account?.trim() ?? '';
  if (own.isNotEmpty) return own.toUpperCase();
  final region = device?.trim() ?? '';
  return region.isEmpty ? null : region.toUpperCase();
}

/// [ownCountryCode] for the signed-in account on this device.
final Provider<String?> ownCountryProvider = Provider<String?>(
  (ref) => ownCountryCode(
    account: ref.watch(accountCountryProvider),
    device: ref.watch(deviceRegionProvider),
  ),
);
