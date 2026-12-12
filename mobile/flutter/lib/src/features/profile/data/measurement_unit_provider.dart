import 'dart:async';

import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The length unit the person reads measurements in: the one saved on the
/// account, inches until it is read or when none is saved. Every measurement
/// view and the toggle read and write this one value, and a pick is saved so
/// every export is written in it.
final NotifierProvider<MeasurementUnitController, MeasureUnit>
measurementUnitProvider =
    NotifierProvider<MeasurementUnitController, MeasureUnit>(
      MeasurementUnitController.new,
    );

class MeasurementUnitController extends Notifier<MeasureUnit> {
  bool _picked = false;

  @override
  MeasureUnit build() {
    unawaited(_load());
    return MeasureUnit.inch;
  }

  Future<void> _load() async {
    try {
      final saved = await ref.read(profileRepositoryProvider).measurementUnit();
      if (!ref.mounted || _picked || saved == null) return;
      state = saved == 'cm' ? MeasureUnit.cm : MeasureUnit.inch;
    } on Object {
      return;
    }
  }

  /// Shows [unit] everywhere at once and saves it to the account.
  Future<void> pick(MeasureUnit unit) async {
    _picked = true;
    state = unit;
    try {
      await ref
          .read(profileRepositoryProvider)
          .setMeasurementUnit(unit == MeasureUnit.cm ? 'cm' : 'in');
    } on Object {
      return;
    }
  }
}
