import 'package:flutter_timezone/flutter_timezone.dart';

/// The device's IANA time zone name (`Africa/Lagos`), or `UTC` when the
/// platform cannot say.
Future<String> deviceTimezone() async {
  try {
    final info = await FlutterTimezone.getLocalTimezone();
    return info.identifier.isEmpty ? 'UTC' : info.identifier;
  } on Object {
    return 'UTC';
  }
}
