import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// True while the Capture flow shows its measurements; the adaptive frame
/// reads it to give that step the rail and the column of the You tab.
final Provider<ValueNotifier<bool>> captureResultsProvider =
    Provider<ValueNotifier<bool>>((ref) {
      final shown = ValueNotifier<bool>(false);
      ref.onDispose(shown.dispose);
      return shown;
    });
