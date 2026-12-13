import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

const MethodChannel _channel = MethodChannel(
  'io.cuesoft.apparule/app_settings',
);

/// Opens the app's own page in system Settings, where camera access that was
/// declined can be turned on again: `app-settings:` on iOS, the app details
/// page on Android. A platform that cannot open it does nothing.
Future<void> openAppSettings() async {
  try {
    if (defaultTargetPlatform == TargetPlatform.android) {
      await _channel.invokeMethod<bool>('open');
    } else {
      await launchUrl(Uri.parse('app-settings:'));
    }
  } on Object {
    return;
  }
}
