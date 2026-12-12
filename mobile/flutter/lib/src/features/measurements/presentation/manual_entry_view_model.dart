import 'dart:async';

import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/features/measurements/presentation/vault_actions.dart';
import 'package:apparule/src/features/profile/data/measurement_unit_provider.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

export 'package:apparule/src/features/measurements/domain/measurement_template.dart';

part 'manual_entry_view_model.freezed.dart';
part 'manual_entry_view_model.g.dart';

/// The profile's A-10 template — null interposes the one-time chooser on
/// the manual entry screen. Auto-disposes with the route, so a Settings
/// edit is picked up on the next visit.
@riverpod
Future<MeasurementTemplate?> manualTemplate(Ref ref) async {
  // A designer typing for a client reads the client's measurement set.
  final client = ref.watch(clientTargetProvider);
  if (client != null) return client.template;
  final me = await ref.watch(profileRepositoryProvider).me();
  return me?.measurementTemplate;
}

@freezed
abstract class ManualEntryState with _$ManualEntryState {
  const factory ManualEntryState({
    /// Entered values, canonical cm (MI-13: unit is display-only,
    /// inches by default — A-9).
    @Default(<String, double>{}) Map<String, double> valuesCm,
    @Default(MeasureUnit.inch) MeasureUnit unit,

    /// The height beside the values (R130): required to save, canonical cm,
    /// null while the box is empty or outside 100 to 230 cm. A manual session
    /// with a height also builds the 3D body.
    double? heightCm,

    /// The optional weight beside the height (canonical kg, 25 to 300).
    double? weightKg,
    @Default(false) bool saving,

    /// Save landed — the screen routes to the vault (C7).
    @Default(false) bool saved,
  }) = _ManualEntryState;
}

extension ManualEntryStateX on ManualEntryState {
  /// A value and a height inside the gate (R130); the weight is optional.
  bool get canSave => valuesCm.isNotEmpty && heightInRange(heightCm);
}

/// MI-13 manual entry (1:1 with `ManualEntryScreen`) — the C6 fallback
/// path for QC that never clears or a denied camera; saves a
/// `method: manual` session (confidence null, capture-qc.md §4) with the
/// height and optional weight typed above the rows (R130).
@riverpod
class ManualEntryViewModel extends _$ManualEntryViewModel {
  @override
  ManualEntryState build() {
    // Your own last height is the starting point; a client's is not yours.
    if (ref.read(clientTargetProvider) == null) unawaited(_prefillHeight());
    return ManualEntryState(unit: ref.read(measurementUnitProvider));
  }

  Future<void> _prefillHeight() async {
    final height = await ref
        .read(measurementRepositoryProvider)
        .lastInputHeightCm();
    if (!ref.mounted || height == null || state.heightCm != null) return;
    state = state.copyWith(heightCm: height);
  }

  void setHeight(double? heightCm) {
    state = state.copyWith(heightCm: heightCm);
  }

  void setWeight(double? weightKg) {
    state = state.copyWith(weightKg: weightKg);
  }

  void setValue(String name, double? valueCm) {
    final values = Map<String, double>.of(state.valuesCm);
    if (valueCm == null) {
      values.remove(name);
    } else {
      values[name] = valueCm;
    }
    state = state.copyWith(valuesCm: values);
  }

  void setUnit(MeasureUnit unit) {
    state = state.copyWith(unit: unit);
    unawaited(ref.read(measurementUnitProvider.notifier).pick(unit));
  }

  /// A-10 one-time chooser pick — persists to the profile (the PATCH /me
  /// analogue) and refreshes [manualTemplate] so the rows swap in place.
  Future<void> pickTemplate(MeasurementTemplate template) async {
    if (state.saving) return;
    state = state.copyWith(saving: true);
    await ref.read(profileRepositoryProvider).setMeasurementTemplate(template);
    ref.invalidate(manualTemplateProvider);
    if (!ref.mounted) return;
    state = state.copyWith(saving: false);
  }

  /// Saves through the VaultActions façade (CLASS 1 lock) — its declared
  /// fan-out re-derives the C7 list AND the C9 header's MI-11 freshness
  /// ring (D16).
  Future<void> save() async {
    if (!state.canSave || state.saving) return;
    state = state.copyWith(saving: true);
    final client = ref.read(clientTargetProvider);
    if (client != null) {
      await ref
          .read(clientBookRepositoryProvider)
          .addManualSession(
            client.clientId,
            state.valuesCm,
            heightCm: state.heightCm,
            weightKg: state.weightKg,
          );
    } else {
      await ref
          .read(vaultActionsProvider.notifier)
          .saveManualEntry(
            state.valuesCm,
            heightCm: state.heightCm,
            weightKg: state.weightKg,
          );
    }
    if (!ref.mounted) return;
    state = state.copyWith(saving: false, saved: true);
  }
}
