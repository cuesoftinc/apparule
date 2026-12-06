import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The phone's region code (`NG`, `US`); tests override it.
final Provider<String?> deviceRegionProvider = Provider<String?>(
  (ref) => PlatformDispatcher.instance.locale.countryCode,
);

/// The height unit every height screen follows (C68): starts from the phone
/// region, then holds the last explicit pick, which persists.
final NotifierProvider<HeightUnitController, HeightUnit>
heightUnitControllerProvider =
    NotifierProvider<HeightUnitController, HeightUnit>(
      HeightUnitController.new,
    );

class HeightUnitController extends Notifier<HeightUnit> {
  bool _picked = false;

  @override
  HeightUnit build() {
    unawaited(_hydrate());
    return heightUnitForRegion(ref.read(deviceRegionProvider));
  }

  Future<void> _hydrate() async {
    final stored = await ref.read(persistenceServiceProvider).readHeightUnit();
    if (!ref.mounted || _picked) return;
    for (final unit in HeightUnit.values) {
      if (unit.name == stored) state = unit;
    }
  }

  Future<void> set(HeightUnit unit) async {
    _picked = true;
    state = unit;
    await ref.read(persistenceServiceProvider).writeHeightUnit(unit.name);
  }
}
