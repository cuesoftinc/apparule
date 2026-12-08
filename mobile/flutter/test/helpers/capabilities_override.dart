import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

/// A fixed capabilities report: [known] answered by the server this session
/// unless [confirmed] is false (a cached answer, or none while [known] is
/// null), and settled unless [settled] is false (the first read still runs).
Override capabilitiesAre(
  Capabilities? known, {
  bool confirmed = true,
  bool settled = true,
}) => capabilitiesProvider.overrideWith(
  () => _Fixed(
    CapabilityReport(known: known, confirmed: confirmed, settled: settled),
  ),
);

class _Fixed extends CapabilitiesController {
  _Fixed(this._report);

  final CapabilityReport _report;

  @override
  CapabilityReport build() => _report;
}
