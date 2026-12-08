import 'dart:async';

import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

/// A fixed capabilities report: [known] answered by the server this session
/// unless [confirmed] is false (a cached answer, or none while [known] is
/// null), settled unless [settled] is false (the first read still runs), and
/// with a new read running when [reading] is true (Try Again).
Override capabilitiesAre(
  Capabilities? known, {
  bool confirmed = true,
  bool settled = true,
  bool reading = false,
}) => capabilitiesProvider.overrideWith(
  () => _Fixed(
    CapabilityReport(
      known: known,
      confirmed: confirmed,
      settled: settled,
      reading: reading,
    ),
  ),
);

class _Fixed extends CapabilitiesController {
  _Fixed(this._report);

  final CapabilityReport _report;

  @override
  CapabilityReport build() => _report;
}

/// A report a test changes while the app runs.
class ChangingCapabilities extends CapabilitiesController {
  ChangingCapabilities(this._first);

  final CapabilityReport _first;

  @override
  CapabilityReport build() => _first;

  // A test seam: the server's answer changes under a running app.
  // ignore: use_setters_to_change_properties
  void answer(CapabilityReport report) => state = report;
}

/// Starts on the controller's first report; change it through
/// [ChangingCapabilities.answer].
Override changingCapabilities(ChangingCapabilities controller) =>
    capabilitiesProvider.overrideWith(() => controller);

/// A server whose reads the test answers one by one, with [cached] kept on
/// the device from an earlier run.
class ScriptedCapabilitiesSource implements CapabilitiesSource {
  ScriptedCapabilitiesSource({this.cached});

  Capabilities? cached;
  final List<Completer<Capabilities>> reads = <Completer<Capabilities>>[];

  @override
  Future<Capabilities> fetch() {
    final read = Completer<Capabilities>();
    reads.add(read);
    return read.future;
  }

  @override
  Future<Capabilities?> readCached() async => cached;

  @override
  Future<void> writeCached(Capabilities capabilities) async =>
      cached = capabilities;

  @override
  Duration get refreshEvery => const Duration(hours: 1);
}

/// The app reads its report from [source].
Override capabilitiesFromSource(CapabilitiesSource source) =>
    capabilitiesSourceProvider.overrideWithValue(source);
