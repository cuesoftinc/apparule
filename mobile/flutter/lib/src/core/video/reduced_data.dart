import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const MethodChannel _channel = MethodChannel(
  'io.cuesoft.apparule/reduced_data',
);

/// Whether the platform asks apps to save data: Low Data Mode on iOS, Data
/// Saver on a metered network on Android. Low Power Mode and Battery Saver do
/// not count: muted feed videos still autoplay under them, as on other social
/// apps. A platform that cannot answer says no.
Future<bool> platformReducedData() async {
  try {
    return await _channel.invokeMethod<bool>('isReduced') ?? false;
  } on Object {
    return false;
  }
}

/// True while the platform's reduced-data setting is on; feed videos then
/// show their poster with a play glyph and start on a tap. Read once before
/// the first frame ([prime]), so a cold start under Low Data Mode never
/// autoplays, and again each time the app comes back to the foreground.
class ReducedData extends Notifier<bool> with WidgetsBindingObserver {
  static bool _primed = false;

  /// Reads the setting before the app starts; bootstrap awaits it.
  static Future<void> prime() async => _primed = await platformReducedData();

  @override
  bool build() {
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(this));
    unawaited(_read());
    return _primed;
  }

  Future<void> _read() async {
    final reduced = await platformReducedData();
    if (ref.mounted) state = reduced;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_read());
  }
}

final NotifierProvider<ReducedData, bool> reducedDataProvider =
    NotifierProvider<ReducedData, bool>(ReducedData.new);
